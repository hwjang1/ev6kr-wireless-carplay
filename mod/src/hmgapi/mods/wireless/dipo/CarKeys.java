package hmgapi.mods.wireless.dipo;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.os.SystemClock;

import java.lang.reflect.Field;
import java.lang.reflect.Method;

import hmgapi.hook.MethodHook;

/**
 * EV6 KR (mod 0.2.1): the steering wheel's call and voice buttons, and CarPlay music after the
 * car is switched off and on, in DiPO. Each is a setting, applied at the next restart. DiPO
 * is HKMC_DiPO 260902 (md5 caf67d3b): these hooks are on its own (obfuscated) methods, found
 * by name and signature; a method that isn't there turns only that part off, with a log line.
 *
 * Call button (call_key_phone): DiPO's call key handler (DipoService's static a(svc, action,
 * flags), "onKeyForService() performPhoneKey Call Key") sends HookSwitch with no call, or, when
 * the CarPlay screen isn't up, shows a "no call" notice. With no call, a short press opens
 * CarPlay's Phone app instead: DipoActivity with CarPlayMode 2, as DiPO's own phone display
 * (updateDisplay mode 2: takes the screen, then requestUI("mobilephone:")). A call is
 * DiPO's co(): CarPlay's own phone call mode (the CarPlay session's modes, no iAP2 needed;
 * it's 1 from the first ring on: 2026-11-10 22:49:48, 70 ms after the iAP2 call status) or
 * the call state updates' status. Up to 0.2.8 only while the call state updates ran
 * (Bridge.sCallState), so the button did nothing in sessions without them: the phone kept
 * iAP2 on Bluetooth (2026-11-12 08:45), its CarPlay-channel iAP2 stopped after the link
 * sync (2026-11-14 14:48), or the press came before they started (2026-11-14 10:45).
 * Since 0.2.9 it doesn't need them. Calls (ringing, active, held, dialing) and long presses stay DiPO's, and so
 * does a Bluetooth phone call (0.2.2): with a second phone on the car's Bluetooth while the first
 * one is on CarPlay, a call on that phone is the car's own hands-free call, which DiPO's caller
 * list doesn't have. Its status is DiPO's own (BluetoothHfDevice.getMobisBTStatus(10), 0 =
 * idle; it stayed 0 through CarPlay calls on 2026-11-10).
 *
 * Voice button (siri_key): with CarPlay connected and neither Siri nor the car's voice
 * recognition running, system_server sends the voice button to both (SEND_PTT_TO_VR_CARPLAYSIRI):
 * a short press is the car's voice recognition, and DiPO only prewarms Siri; Siri starts on a
 * long press. SystemHooks sends it to DiPO only; here DiPO's voice key handler (private
 * l(action, flags)) sends Siri's ButtonDown at the press and ButtonUp at the release, so a
 * short press opens Siri (it stays open), and a hold is push-to-talk as before. Not during a
 * CarPlay call (DiPO ignores the button then, before this handler).
 *
 * Star key "Apple CarPlay 지도" (0.2.2): HMG-API's star key actions send a plain broadcast
 * (ACTION_MAPS); here it becomes DiPO's own star key shortcut (DIPO_CUSTOM_SHORTCUT) with
 * CarPlayMode 1, which DiPO's receiver passes to DipoActivity: updateDisplay mode 1 is
 * displayMap(), requestUI("maps:"). The iPhone picks the navigation app it shows. Everything
 * else (CarPlay not connected, screen off, emergency mode) is DiPO's shortcut as it is. With
 * DipoActivity already in front DiPO's shortcut does nothing, so then DipoActivity gets
 * CarPlayMode 1 directly, as the call button does with 2.
 *
 * CarPlay maps at the first connection (auto_maps, 0.3.1): the first wireless CarPlay session
 * after the car is switched on opens CarPlay's map, the star key's way (openMaps). Armed when
 * DiPO starts with the head unit, and again when a session ends at ACC off (the head unit can
 * stay up through a short stop). It waits, up to AUTO_MAPS_WINDOW_MS, while DiPO's own
 * shortcut would skip or the screen isn't the driver's to take: the start-up notice not yet
 * confirmed (DiPO: stepofspec 50 or more and sys.boot.confirm_screen false), the rear or front
 * camera on (DiPO asks ModeManager.isRearViewOn and PgsManager), the screen off. A session that
 * ends before then leaves it armed for the next one; reconnects during the drive change nothing.
 *
 * CarPlay music after a restart (audio_resume): at ACC off DiPO borrows the main audio
 * (borrow id ACC_OFF_DELAYD_MODE), and that change of owner saves "the last audio wasn't
 * CarPlay" (setCpAudioLastMode false, DipoService.C(false)). At the next connection DiPO then
 * lets the iPhone take the audio only when the user starts playback (UserInitiated), so the
 * music doesn't come back by itself (EV6 KR, 2026-11-10 18:48:11). A false while the car is
 * at ACC off (MicomPowerManager power status DELAYMODE 6, PRESYSTEMOFF 7, OFF 0xff) is not
 * saved. Switching to another source with the car on still saves it.
 */
final class CarKeys {
    private CarKeys() {}

    static final String DIPO_SERVICE = "com.daudio.app.dipo.service.DipoService";
    static final String DIPO_ACTIVITY = "com.daudio.app.dipo.ui.DipoActivity";
    static final String SIRI_ACTION = "com.daudio.app.dipo.telechips.CarPlaySiriAction";
    static final int ACTION_DOWN = 0, ACTION_UP = 1;
    static final int FLAG_CANCELED = 0x20, FLAG_LONG_PRESS = 0x80, FLAG_CANCELED_LONG_PRESS = 0x100;
    /** DipoActivity's CarPlayMode extra (DiPO's updateDisplay): 1 maps, 2 phone */
    static final int CARPLAY_MODE_MAPS = 1, CARPLAY_MODE_PHONE = 2;
    /** the mod's star key broadcast (mod.json provides.star_key "carplay_maps") and DiPO's own */
    static final String ACTION_MAPS = "hmgapi.mods.wireless.CARPLAY_MAPS";
    static final String DIPO_SHORTCUT = "com.hkmc.intent.action.DIPO_CUSTOM_SHORTCUT";
    /** BluetoothHfDevice.getMobisBTStatus: what DiPO asks for its Bluetooth call status */
    static final int MOBIS_BT_CALL_STATUS = 10;
    /** MicomPowerConstants.AccStatus: the car going off */
    static final int ACC_DELAYMODE = 6, ACC_PRESYSTEMOFF = 7, ACC_OFF = 0xff;
    /** auto_maps: first try after the session start, then every retry until the window ends */
    static final long AUTO_MAPS_DELAY_MS = 3000, AUTO_MAPS_RETRY_MS = 1000, AUTO_MAPS_WINDOW_MS = 120000;
    /** DiPO started this long after power-on is a restart of DiPO, not the car's start: not armed */
    static final long AUTO_MAPS_BOOT_MS = 300000;

    static ClassLoader cl;
    static Context context;
    private static Method sCo, sFx, sCallers, sSize, sSiri;
    private static Object sSiriDown, sSiriUp;
    /** the call key press now: a long press was seen (DiPO's own hK) */
    private static volatile boolean sCallLong;
    /** the voice key press now is ours (we sent Siri's ButtonDown) */
    private static volatile boolean sSiriOwn;
    /** DiPO's Bluetooth phone helper (a DipoService field) and its BluetoothHfDevice, found by type */
    private static Field sHfHolder, sHfDevice;
    private static Method sMobisStatus;
    private static volatile boolean sHfMissingLogged;
    private static Object sPower;
    private static Method sPowerStatus;
    /** auto_maps: the setting, armed for the next wireless session, the current try's number */
    private static boolean sAutoMaps;
    private static volatile boolean sMapsArmed;
    private static volatile int sMapsGen;
    private static Object sModes, sPgs;
    private static Method sRearView, sScreenOn, sFrontView, sDrivingRearView;
    private static boolean sScreenStateMissingLogged;

    static void start(ClassLoader loader, Context c, boolean callKey, boolean siriKey, boolean audioResume, boolean autoMaps) {
        cl = loader;
        context = c;
        Class<?> svc;
        try {
            svc = cl.loadClass(DIPO_SERVICE);
        } catch (Throwable t) {
            Dipo.error("keys: no DipoService", t);
            return;
        }
        if (callKey) callKey(svc);
        if (siriKey) siriKey(svc);
        if (audioResume) audioResume(svc);
        mapsShortcut(c);
        sAutoMaps = autoMaps;
        if (autoMaps) {
            long up = SystemClock.elapsedRealtime();
            sMapsArmed = up < AUTO_MAPS_BOOT_MS;
            Dipo.log("keys: CarPlay maps at the first wireless connection " + (sMapsArmed ? "after this start"
                    : "after the next ACC off (DiPO started " + up / 1000 + " s after power-on: a DiPO restart)"));
        }
    }

    // ---- star key: CarPlay maps

    private static void mapsShortcut(final Context c) {
        try {
            c.registerReceiver(new BroadcastReceiver() {
                @Override
                public void onReceive(Context ctx, Intent in) {
                    if (!Dipo.mod.enabled()) return;   // the mod turned off: nothing
                    openMaps(c, "star key");
                }
            }, new IntentFilter(ACTION_MAPS));
        } catch (Throwable t) {
            Dipo.error("keys: star key CarPlay maps receiver", t);
        }
    }

    /** CarPlay's map screen: DiPO's own star key shortcut with CarPlayMode 1 */
    static void openMaps(Context c, String why) {
        if (dipoInFront(c)) {
            // DiPO's shortcut does nothing while DipoActivity is in front (2026-11-12):
            // DipoActivity itself takes the mode, as for the call button
            Intent i = new Intent();
            i.setClassName(c.getPackageName(), DIPO_ACTIVITY);
            i.putExtra("CarPlayMode", CARPLAY_MODE_MAPS);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            c.startActivity(i);
            Dipo.log("keys: " + why + ": CarPlay maps (CarPlay on screen)");
            return;
        }
        Intent i = new Intent(DIPO_SHORTCUT);
        i.setPackage(c.getPackageName());
        i.putExtra("CarPlayMode", CARPLAY_MODE_MAPS);
        c.sendBroadcast(i);
        Dipo.log("keys: " + why + ": CarPlay maps");
    }

    // ---- CarPlay maps at the first wireless connection after the car is switched on

    /** Bridge: a CarPlay session started */
    static void onSessionStarted(boolean wireless) {
        if (!sAutoMaps || !wireless || !sMapsArmed) return;
        final int gen = ++sMapsGen;
        final long until = SystemClock.elapsedRealtime() + AUTO_MAPS_WINDOW_MS;
        Bridge.handler().postDelayed(new Runnable() {
            private String mWaiting;

            @Override
            public void run() {
                try {
                    if (gen != sMapsGen || !sMapsArmed || !Dipo.mod.enabled()) return;
                    if (!Bridge.sCpWireless) {
                        Dipo.log("keys: CarPlay ended before its maps opened: the next connection opens them");
                        return;
                    }
                    if (carGoingOff()) {
                        Dipo.log("keys: CarPlay connected with the car off: the next connection opens its maps");
                        return;
                    }
                    String wait = mapsWait();
                    if (wait != null) {
                        if (SystemClock.elapsedRealtime() >= until) {
                            sMapsArmed = false;
                            Dipo.log("keys: CarPlay maps at the first connection not opened (" + wait + " for " + AUTO_MAPS_WINDOW_MS / 1000 + " s)");
                            return;
                        }
                        if (!wait.equals(mWaiting)) Dipo.log("keys: CarPlay maps at the first connection waits: " + wait);
                        mWaiting = wait;
                        Bridge.handler().postDelayed(this, AUTO_MAPS_RETRY_MS);
                        return;
                    }
                    sMapsArmed = false;
                    openMaps(context, "first connection after the car was switched on");
                } catch (Throwable t) {
                    sMapsArmed = false;
                    Dipo.error("keys: CarPlay maps at the first connection", t);
                }
            }
        }, AUTO_MAPS_DELAY_MS);
    }

    /** Bridge: a CarPlay session ended. At ACC off the next connection is the car's next start. */
    static void onSessionEnded() {
        if (!sAutoMaps) return;
        sMapsGen++;   // a try still waiting stops
        if (!sMapsArmed && carGoingOff()) {
            sMapsArmed = true;
            Dipo.log("keys: CarPlay ended at ACC off: the next connection opens CarPlay maps");
        }
    }

    /** why the maps can't be opened now, or null */
    static String mapsWait() {
        // DiPO's shortcut skips while the start-up notice isn't confirmed (its i/e.hP() and ix())
        if (intProp("ro.product.opt.stepofspec") >= 50 && !boolProp("sys.boot.confirm_screen")) return "start-up notice on screen";
        screenState();
        if (call(sModes, sRearView, false)) return "rear camera on";
        if (call(sPgs, sFrontView, false) || call(sPgs, sDrivingRearView, false)) return "camera view on";
        if (!call(sModes, sScreenOn, true)) return "screen off";
        return null;
    }

    private static synchronized void screenState() {
        if (sModes != null || sScreenStateMissingLogged) return;
        try {
            Class<?> m = Class.forName("com.hkmc.mode.ModeManager");
            sModes = m.getConstructor(Context.class).newInstance(context);
            sRearView = m.getMethod("isRearViewOn");
            sScreenOn = m.getMethod("isScreenOn");
            Class<?> p = Class.forName("com.hkmc.pgs.PgsManager");
            sPgs = p.getConstructor(Context.class).newInstance(context);
            sFrontView = p.getMethod("isFrontViewOn");
            sDrivingRearView = p.getMethod("isDrivingRearViewOn");
        } catch (Throwable t) {
            sScreenStateMissingLogged = true;
            Dipo.error("keys: camera and screen state (CarPlay maps at the first connection checks only the start-up notice)", t);
        }
    }

    /** a state method's answer; the fallback when it isn't there or fails */
    private static boolean call(Object o, Method m, boolean fallback) {
        if (o == null || m == null) return fallback;
        try {
            return (Boolean) m.invoke(o);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private static int intProp(String key) {
        try {
            return Integer.parseInt(Bridge.prop(key, "0").trim());
        } catch (Throwable t) {
            return 0;
        }
    }

    /** SystemProperties.getBoolean's reading of a value */
    private static boolean boolProp(String key) {
        String v = Bridge.prop(key, "").trim();
        return v.equals("1") || v.equals("y") || v.equals("yes") || v.equals("on") || v.equals("true");
    }

    // ---- call button

    private static void callKey(final Class<?> svc) {
        try {
            sCo = svc.getDeclaredMethod("co");   // isCPCalling
            sFx = svc.getDeclaredMethod("fX");   // a telematics (TMU) call
            sCallers = svc.getDeclaredMethod("fR");   // its caller list (i/c)
            sCo.setAccessible(true);
            sFx.setAccessible(true);
            sCallers.setAccessible(true);
            sSize = sCallers.getReturnType().getDeclaredMethod("size");
            sSize.setAccessible(true);
            hmgapi.hook.Hooks.findAndHookMethod(svc, "a", svc, int.class, int.class, new MethodHook() {
                @Override
                protected void beforeHookedMethod(Param p) {
                    if (!Dipo.mod.enabled()) return;   // the mod turned off: DiPO as stock
                    if (onCallKey(p.args[0], (Integer) p.args[1], (Integer) p.args[2])) p.setResult(null);
                }
            });
            Dipo.log("keys: call button opens CarPlay Phone when there's no call");
        } catch (Throwable t) {
            Dipo.error("keys: call button hook (DiPO's call key handler not found)", t);
        }
    }

    /** true: the press is handled here (DiPO's handler is skipped) */
    static boolean onCallKey(Object svc, int action, int flags) {
        try {
            if (action == ACTION_DOWN) {
                sCallLong = (flags & FLAG_LONG_PRESS) != 0;
                return false;
            }
            if (action != ACTION_UP) return false;
            boolean longPress = sCallLong || (flags & (FLAG_LONG_PRESS | FLAG_CANCELED_LONG_PRESS)) != 0;
            sCallLong = false;
            if ((flags & FLAG_CANCELED) != 0 || longPress) return false;
            if (!Bridge.sCpWireless) {
                Dipo.log("keys: call button: DiPO's (no wireless CarPlay)");
                return false;
            }
            // co(): CarPlay's own phone call mode (ringing too) or DiPO's call status
            boolean calling = Boolean.TRUE.equals(sCo.invoke(svc));
            boolean tmu = Boolean.TRUE.equals(sFx.invoke(svc));
            Object callers = sCallers.invoke(svc);
            int n = callers == null ? -1 : (Integer) sSize.invoke(callers);
            int bt = btCallStatus(svc);
            boolean updates = Bridge.sCallState;
            if (calling || tmu || n != 0 || bt > 0) {
                Dipo.log("keys: call button: DiPO's (call: carplay " + calling + ", tmu " + tmu + ", callers " + n + ", bluetooth " + bt
                        + (updates ? "" : ", no call state updates") + ")");
                return false;
            }
            Intent i = new Intent();
            i.setClassName(context.getPackageName(), DIPO_ACTIVITY);
            i.putExtra("CarPlayMode", CARPLAY_MODE_PHONE);
            i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(i);
            Dipo.log("keys: call button with no call: CarPlay Phone" + (updates ? "" : " (no call state updates: CarPlay's call mode says no call)"));
            return true;
        } catch (Throwable t) {
            Dipo.error("keys: call button", t);
            return false;
        }
    }

    /**
     * The car's Bluetooth phone call status as DiPO reads it (0 idle), or -1 when it can't be read.
     * DiPO's helper and its BluetoothHfDevice are found by type, not by DiPO's obfuscated names.
     */
    static int btCallStatus(Object svc) {
        try {
            if (sMobisStatus == null) {
                Class<?> hf = svc.getClass().getClassLoader().loadClass("com.broadcom.bt.hfdevice.BluetoothHfDevice");
                for (Field f : svc.getClass().getDeclaredFields()) {
                    Class<?> t = f.getType();
                    if (!t.getName().startsWith("com.daudio.app.dipo.")) continue;   // DiPO's own helpers only
                    for (Field g : t.getDeclaredFields()) {
                        if (g.getType() == hf) {
                            sHfHolder = f;
                            sHfDevice = g;
                            break;
                        }
                    }
                    if (sHfDevice != null) break;
                }
                if (sHfDevice == null) {
                    if (!sHfMissingLogged) {
                        sHfMissingLogged = true;
                        Dipo.log("keys: DiPO's Bluetooth phone status not found: a Bluetooth call isn't told apart");
                    }
                    return -1;
                }
                sHfHolder.setAccessible(true);
                sHfDevice.setAccessible(true);
                sMobisStatus = hf.getMethod("getMobisBTStatus", int.class);
            }
            Object holder = sHfHolder.get(svc);
            Object dev = holder == null ? null : sHfDevice.get(holder);
            if (dev == null) return -1;
            return (Integer) sMobisStatus.invoke(dev, MOBIS_BT_CALL_STATUS);
        } catch (Throwable t) {
            if (!sHfMissingLogged) {
                sHfMissingLogged = true;
                Dipo.error("keys: Bluetooth phone status", t);
            }
            return -1;
        }
    }

    /** DipoActivity is the top activity (DiPO's own check: ActivityManager.getRunningTasks) */
    static boolean dipoInFront(Context c) {
        try {
            android.app.ActivityManager am = (android.app.ActivityManager) c.getSystemService(Context.ACTIVITY_SERVICE);
            java.util.List<android.app.ActivityManager.RunningTaskInfo> t = am.getRunningTasks(1);
            return t != null && !t.isEmpty() && t.get(0).topActivity != null
                    && DIPO_ACTIVITY.equals(t.get(0).topActivity.getClassName());
        } catch (Throwable e) {
            return false;   // DiPO's shortcut then, as before
        }
    }

    // ---- voice button

    private static void siriKey(final Class<?> svc) {
        try {
            Class<?> action = cl.loadClass(SIRI_ACTION);
            sSiri = svc.getDeclaredMethod("requestSiriAction", action);
            sSiri.setAccessible(true);
            sSiriDown = enumValue(action, "ButtonDown");
            sSiriUp = enumValue(action, "ButtonUp");
            hmgapi.hook.Hooks.findAndHookMethod(svc, "l", int.class, int.class, new MethodHook() {
                @Override
                protected void beforeHookedMethod(Param p) {
                    if (!Dipo.mod.enabled()) return;   // the mod turned off: DiPO as stock
                    if (onVoiceKey(p.thisObject, (Integer) p.args[0], (Integer) p.args[1])) p.setResult(null);
                }
            });
            Dipo.log("keys: voice button opens Siri with a short press while CarPlay is connected");
        } catch (Throwable t) {
            Dipo.error("keys: voice button hook (DiPO's voice key handler not found)", t);
        }
    }

    @SuppressWarnings({ "unchecked", "rawtypes" })
    private static Object enumValue(Class<?> c, String name) {
        return Enum.valueOf((Class) c, name);
    }

    /** true: the press is handled here (DiPO's handler is skipped) */
    static boolean onVoiceKey(Object svc, int action, int flags) {
        try {
            if (!Bridge.sCpWireless) return false;
            if (action == ACTION_DOWN) {
                if (sSiriOwn) return true;   // the same press held: its long press is ours too
                if ((flags & FLAG_LONG_PRESS) != 0) return false;   // a press that started before
                sSiriOwn = true;
                sSiri.invoke(svc, sSiriDown);
                Dipo.log("keys: voice button: Siri (button down)");
                return true;
            }
            if (action == ACTION_UP && sSiriOwn) {
                sSiriOwn = false;
                sSiri.invoke(svc, sSiriUp);
                return true;
            }
            return false;
        } catch (Throwable t) {
            sSiriOwn = false;
            Dipo.error("keys: voice button", t);
            return false;
        }
    }

    // ---- CarPlay music after a restart

    private static void audioResume(final Class<?> svc) {
        try {
            hmgapi.hook.Hooks.findAndHookMethod(svc, "C", boolean.class, new MethodHook() {
                @Override
                protected void beforeHookedMethod(Param p) {
                    if (!Dipo.mod.enabled()) return;   // the mod turned off: DiPO as stock
                    if (Boolean.FALSE.equals(p.args[0]) && carGoingOff()) {
                        p.setResult(null);
                        Dipo.log("keys: CarPlay audio given up at ACC off: kept as the last audio (music comes back at the next connection)");
                    }
                }
            });
            Dipo.log("keys: CarPlay audio stays the last audio through ACC off");
        } catch (Throwable t) {
            Dipo.error("keys: CarPlay audio last mode hook (DiPO's setCpAudioLastMode not found)", t);
        }
    }

    /** the car is at ACC off (DiPO's own power status listener got DELAYMODE before it borrows the audio) */
    static boolean carGoingOff() {
        int s = powerStatus();
        return s == ACC_DELAYMODE || s == ACC_PRESYSTEMOFF || s == ACC_OFF;
    }

    static synchronized int powerStatus() {
        try {
            if (sPower == null) {
                Class<?> m = Class.forName("com.hkmc.power.MicomPowerManager");
                sPower = m.getConstructor(Context.class).newInstance(context);
                sPowerStatus = m.getMethod("getPowerStatus");
            }
            return (Integer) sPowerStatus.invoke(sPower);
        } catch (Throwable t) {
            Dipo.error("keys: power status", t);
            return -1;
        }
    }
}
