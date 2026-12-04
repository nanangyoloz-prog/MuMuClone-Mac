import android.content.ClipData;
import android.os.IBinder;
import android.os.Process;
import android.os.SystemClock;
import android.util.Base64;
import android.view.InputDevice;
import android.view.InputEvent;
import android.view.KeyCharacterMap;
import android.view.KeyEvent;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.lang.reflect.Method;
import java.nio.charset.StandardCharsets;

public class ClipHelper {
    private static String callingPackageForUid() {
        int uid = Process.myUid();
        if (uid == 1000) return "android";
        if (uid == 0) return "root";
        return "com.android.shell";
    }

    private static Object getClipboardService() throws Exception {
        Class<?> sm = Class.forName("android.os.ServiceManager");
        IBinder binder = (IBinder) sm.getMethod("getService", String.class).invoke(null, "clipboard");
        if (binder == null) {
            throw new IllegalStateException("Clipboard binder service unavailable");
        }
        Class<?> stub = Class.forName("android.content.IClipboard$Stub");
        return stub.getMethod("asInterface", IBinder.class).invoke(null, binder);
    }

    private static Object getInputService() throws Exception {
        Class<?> sm = Class.forName("android.os.ServiceManager");
        IBinder binder = (IBinder) sm.getMethod("getService", String.class).invoke(null, "input");
        if (binder == null) {
            throw new IllegalStateException("Input binder service unavailable");
        }
        Class<?> stub = Class.forName("android.hardware.input.IInputManager$Stub");
        return stub.getMethod("asInterface", IBinder.class).invoke(null, binder);
    }

    private static Method findInjectMethod(Object inputSvc) throws Exception {
        for (Method m : inputSvc.getClass().getMethods()) {
            if ("injectInputEvent".equals(m.getName())) {
                Class<?>[] pt = m.getParameterTypes();
                if (pt.length == 2 && pt[0] == InputEvent.class && pt[1] == int.class) {
                    return m;
                }
            }
        }
        throw new NoSuchMethodException("IInputManager.injectInputEvent(InputEvent, int) not found");
    }

    private static void injectCtrlChord(Object inputSvc, Method injectMethod, int keyCode) throws Exception {
        long downTime = SystemClock.uptimeMillis();
        int ctrlMeta = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON;
        int devId = KeyCharacterMap.VIRTUAL_KEYBOARD;
        int src = InputDevice.SOURCE_KEYBOARD;
        int syncMode = 2; // INJECT_INPUT_EVENT_MODE_WAIT_FOR_FINISH

        KeyEvent ctrlDown = new KeyEvent(downTime, downTime, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_CTRL_LEFT, 0, ctrlMeta, devId, 0, 0, src);
        KeyEvent keyDown  = new KeyEvent(downTime, downTime + 2, KeyEvent.ACTION_DOWN, keyCode, 0, ctrlMeta, devId, 0, 0, src);
        KeyEvent keyUp    = new KeyEvent(downTime, downTime + 12, KeyEvent.ACTION_UP, keyCode, 0, ctrlMeta, devId, 0, 0, src);
        KeyEvent ctrlUp   = new KeyEvent(downTime, downTime + 16, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_CTRL_LEFT, 0, 0, devId, 0, 0, src);

        injectMethod.invoke(inputSvc, ctrlDown, syncMode);
        injectMethod.invoke(inputSvc, keyDown, syncMode);
        injectMethod.invoke(inputSvc, keyUp, syncMode);
        injectMethod.invoke(inputSvc, ctrlUp, syncMode);
    }

    private static String readAllStdinTrimmed() throws Exception {
        InputStream in = System.in;
        ByteArrayOutputStream bos = new ByteArrayOutputStream();
        byte[] buf = new byte[4096];
        int n;
        while ((n = in.read(buf)) != -1) {
            bos.write(buf, 0, n);
        }
        return new String(bos.toByteArray(), StandardCharsets.UTF_8).trim();
    }

    private static Object[] buildArgs(Class<?>[] paramTypes, ClipData clip, String pkg) {
        Object[] args = new Object[paramTypes.length];
        int stringIdx = 0;
        for (int i = 0; i < paramTypes.length; i++) {
            Class<?> t = paramTypes[i];
            if (t == ClipData.class) {
                args[i] = clip;
            } else if (t == String.class) {
                args[i] = (stringIdx == 0) ? pkg : null;
                stringIdx++;
            } else if (t == int.class || t == Integer.class) {
                args[i] = 0;
            } else if (t == boolean.class || t == Boolean.class) {
                args[i] = false;
            } else {
                args[i] = null;
            }
        }
        return args;
    }

    private static void setPrimaryClipB64Quiet(Object svc, String pkg, String b64) throws Exception {
        byte[] decoded = Base64.decode(b64, Base64.DEFAULT);
        String text = new String(decoded, StandardCharsets.UTF_8);
        ClipData clip = ClipData.newPlainText("mumuclone", text);

        Method target = null;
        for (Method m : svc.getClass().getMethods()) {
            if ("setPrimaryClip".equals(m.getName())) {
                Class<?>[] pt = m.getParameterTypes();
                if (pt.length >= 2 && pt[0] == ClipData.class) {
                    target = m;
                    break;
                }
            }
        }
        if (target == null) {
            throw new NoSuchMethodException("IClipboard.setPrimaryClip not found");
        }
        Object[] callArgs = buildArgs(target.getParameterTypes(), clip, pkg);
        target.invoke(svc, callArgs);
    }

    private static void getPrimaryClipB64(Object svc, String pkg) throws Exception {
        Method target = null;
        for (Method m : svc.getClass().getMethods()) {
            if ("getPrimaryClip".equals(m.getName())) {
                target = m;
                break;
            }
        }
        if (target == null) {
            throw new NoSuchMethodException("IClipboard.getPrimaryClip not found");
        }
        Object[] callArgs = buildArgs(target.getParameterTypes(), null, pkg);
        ClipData clip = (ClipData) target.invoke(svc, callArgs);
        if (clip == null || clip.getItemCount() == 0) {
            System.out.println("CLIP_B64:");
            return;
        }
        ClipData.Item item = clip.getItemAt(0);
        String text = "";
        if (item.getText() != null) {
            text = item.getText().toString();
        } else if (item.getHtmlText() != null) {
            text = item.getHtmlText();
        } else if (item.getUri() != null) {
            text = item.getUri().toString();
        }
        String b64 = Base64.encodeToString(text.getBytes(StandardCharsets.UTF_8), Base64.NO_WRAP);
        System.out.println("CLIP_B64:" + b64);
    }

    private static void runServe(Object clipSvc, String pkg, Object inputSvc, Method injectMethod) throws Exception {
        BufferedReader reader = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8));
        System.out.println("READY");
        System.out.flush();

        String line;
        while ((line = reader.readLine()) != null) {
            String cmd = line.trim();
            if (cmd.isEmpty()) {
                continue;
            }
            if ("QUIT".equals(cmd)) {
                System.out.println("BYE");
                System.out.flush();
                break;
            }
            try {
                if ("PING".equals(cmd)) {
                    System.out.println("PONG");
                } else if (cmd.startsWith("CTRL ")) {
                    int keyCode = Integer.parseInt(cmd.substring(5).trim());
                    injectCtrlChord(inputSvc, injectMethod, keyCode);
                    System.out.println("OK");
                } else if (cmd.startsWith("SET ")) {
                    String b64 = cmd.substring(4).trim();
                    setPrimaryClipB64Quiet(clipSvc, pkg, b64);
                    System.out.println("OK");
                } else if ("GET".equals(cmd)) {
                    getPrimaryClipB64(clipSvc, pkg);
                } else if (cmd.startsWith("PASTE ")) {
                    String b64 = cmd.substring(6).trim();
                    setPrimaryClipB64Quiet(clipSvc, pkg, b64);
                    Thread.sleep(25);
                    injectCtrlChord(inputSvc, injectMethod, KeyEvent.KEYCODE_V);
                    System.out.println("OK");
                } else if ("PASTE_ONLY".equals(cmd)) {
                    injectCtrlChord(inputSvc, injectMethod, KeyEvent.KEYCODE_V);
                    System.out.println("OK");
                } else if ("COPY".equals(cmd)) {
                    injectCtrlChord(inputSvc, injectMethod, KeyEvent.KEYCODE_C);
                    Thread.sleep(90);
                    getPrimaryClipB64(clipSvc, pkg);
                } else if ("CUT".equals(cmd)) {
                    injectCtrlChord(inputSvc, injectMethod, KeyEvent.KEYCODE_X);
                    Thread.sleep(90);
                    getPrimaryClipB64(clipSvc, pkg);
                } else {
                    System.out.println("ERR:unknown command");
                }
            } catch (Throwable t) {
                String msg = t.getMessage();
                if (msg == null || msg.isEmpty()) {
                    msg = t.getClass().getSimpleName();
                }
                System.out.println("ERR:" + msg.replace('\n', ' '));
            }
            System.out.flush();
        }
    }

    public static void main(String[] args) {
        try {
            if (args.length < 1) {
                System.err.println("Usage: ClipHelper <get-b64|set-b64|ctrl <keycode>|serve> [arg]");
                System.exit(2);
            }
            Object clipSvc = getClipboardService();
            String pkg = callingPackageForUid();
            String mode = args[0];

            if ("set-b64".equals(mode)) {
                String b64 = (args.length >= 2) ? args[1].trim() : readAllStdinTrimmed();
                setPrimaryClipB64Quiet(clipSvc, pkg, b64);
                System.out.println("OK");
            } else if ("get-b64".equals(mode)) {
                getPrimaryClipB64(clipSvc, pkg);
            } else if ("ctrl".equals(mode)) {
                if (args.length < 2) {
                    System.err.println("Usage: ClipHelper ctrl <keycode>");
                    System.exit(2);
                }
                Object inputSvc = getInputService();
                Method injectMethod = findInjectMethod(inputSvc);
                injectCtrlChord(inputSvc, injectMethod, Integer.parseInt(args[1].trim()));
                System.out.println("OK");
            } else if ("serve".equals(mode)) {
                Object inputSvc = getInputService();
                Method injectMethod = findInjectMethod(inputSvc);
                runServe(clipSvc, pkg, inputSvc, injectMethod);
            } else {
                System.err.println("Unknown mode: " + mode);
                System.exit(2);
            }
        } catch (Throwable t) {
            t.printStackTrace(System.err);
            System.exit(1);
        }
    }
}
