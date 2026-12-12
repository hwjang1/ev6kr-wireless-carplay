# 국내형 EV6 무선 카플레이 분석

대상: `ro.build.product=CVEV.KOR.0000.V039.001.260902`, `ro.mobis.onebindir=cvev_kr`, `tcc803x`, Android 4.4.2, `ro.product.opt.stepofspec=110`.
순정 파일은 차량에서 읽기 전용으로 수집해 직접 만든 dex 파서와 `objdump`(Thumb-2)로 분석했습니다. 수집 파일은 저장소에 넣지 않습니다.

## 1. 하드웨어

| 항목 | 결과 |
|---|---|
| 순정 Wi-Fi 칩 | 없음. 보드가 알려 주는 Wi-Fi 모듈 버전이 3이고, 순정 WifiService가 이 값을 "Wi-Fi 하드웨어 없음"으로 처리합니다(38절). `/sys/bus/sdio/devices`도 비어 있음. `/system/wifi`에 `bcmdhd.ko`와 BCM89359 펌웨어 파일만 있음 |
| USB 동글 | `0bda:b812`(RTL88x2BU, 88x2bu 드라이버), 480Mbps. 인터페이스 `rtwlan0`(미사용) / `rtwlan1`(AP, `192.168.43.1/24`) |
| 동글 AP 설정 | `hw_mode=a`, `channel=149`, `ieee80211n=1`(HT20). Mac 기준 신호 -30dBm, ping 손실 0%, 평균 11ms |
| 데이터 USB 포트 | 1개(`4-1`). 동글과 USB 메모리를 동시에 쓰려면 허브 필요 |
| 방화벽 | INPUT/OUTPUT/FORWARD 정책 ACCEPT, 화이트리스트 없음(미국 아이오닉 6과 다름). 동글 데몬이 `rtwlan1` 허용 규칙을 맨 앞에 넣음 |
| Bonjour | `/system/bin/mdnsd` 실행 중, UDP 5353. `rtwlan1`에 IPv6 링크 로컬 주소 있음 |

## 2. 카플레이 네이티브 라이브러리

| 파일 | md5 | 판정 |
|---|---|---|
| `libCarPlayCore.so` | `ef49c09b…` | 국내 V039: Wi-Fi 세션 자체 지원(레시피 `native` 줄) |
| `libCarPlayUtils.so` | `e85385d7…` | AAC/Opus 변환기 내장(레시피 `native` 줄) |
| `libCarPlayAudio.so` | `2b748bf8…` | 미국판과 다른 파일이지만 무선 오디오 포맷 레시피의 검증 영역 5곳이 모두 원본과 일치 → 적용 가능 |
| `libautoreceiver_infobank.so` | `c4fbccdf…` | 안드로이드 오토 길안내 레시피 불일치 → 제외 |
| `libCarPlayCoreUtils.so` | `cf3cc23d…` | 아래 3절의 이름 판별 → 새 레시피 |

## 3. 인터페이스 이름으로 연결 종류 판별

- **`libCarPlayCoreUtils.so` `SocketGetInterfaceInfo`**(Apple CoreUtils): 소켓 인터페이스 이름을 `strcmp`로 비교합니다.
  - `rndis0`, `ncm0` → 8(USB)
  - `wlan0`, `tether` → 2(Wi-Fi)
  - 그 밖(`rtwlan1` 포함) → 1
  - 문자열은 `.rodata` 0x8a2b8부터 8바이트 칸: `rndis0`, `ncm0`, `wlan0`(0x8a2c8), `tether`(0x8a2d0).
  - 동글 인터페이스 이름은 꽂을 때마다 바뀝니다(`rtwlan0`, `rtwlan1`, `rtwlan2`…, 11절).
  - **레시피 `carplay-coreutils-usbwifi`**(0.1.1): 표에 없는 이름의 기본값 `movs r5,#1`(0x4de84)을 `#2`로 바꾸는 1바이트 패치입니다. 이 분기로 오는 경로는 `tether` 비교 실패 하나뿐이고, USB(`ncm0`/`rndis0` → 8)는 그대로입니다.
    0.1.0의 이름 바꾸기(`wlan0`→`rtwlan0`, `tether`→`rtwlan1`)는 `rtwlan2` 이상을 놓쳐서 대체했습니다.
  - HMG-API가 앱 프로세스 메모리에서만 적용하므로 `/system` 파일은 그대로입니다.
- **`libCarPlay.so` `TccCarPlayInternal_GetTccCarPlayTransportTypeFromInterfaceName`**(TCC 포팅 계층): `strstr`로 {`ncm`,`usb`} / {`wlan`,`tether`} 포함 여부를 봅니다. `rtwlan1`은 `wlan`을 포함하므로 이미 Wi-Fi로 판정됩니다.

## 4. iAP2 서버(`com.tcc.iap2server`)

- `Iap2InitInformationMsg.checkSupportsFeatures`:
  - `persist.sys.iap2.wifi`(`t`/`f`) → `iAP2UsedWifiInformation`
  - `persist.iap2.iden.wireless` → `iAP2UsedWirelessTransport`
  - 기능 `com.hkmc.software.connectivity.carplay_wireless`가 있으면 `iAP2UsedBluetoothTransport`, `iAP2UsedWirelessTransport`, `iAP2UsedLegacyBtKeyExchange`를 켬
  - `ro.product.opt.stepofspec >= 999`는 길안내(RouteGuidance)에만 관여
- `Iap2Service.OnSendWifiInformation`:
  - `WifiManager.getWifiApConfiguration()`을 리플렉션으로 호출합니다.
  - 현대 확장 필드 **`ConnectivitySSID`**, **`ConnectivityPSK`**와 `getAuthType()`(WPA2_PSK → 2)을 읽어 `doSendAccessoryConfigurationInformation`을 호출합니다. 인자는 SSID, 비밀번호, 보안 방식, 채널 4개입니다.
  - **채널은 늘 0이고 "있음" 표시도 false라서 실제로는 보내지 않습니다**(smali: `channel` = 0, `if-lez`면 플래그 0). iPhone은 SSID로 스캔해 찾으므로, 대역(2.4/5GHz)과 채널은 iAP2와 무관합니다.
  - **핫스팟이 켜져 있는지(`isWifiApEnabled`)는 검사하지 않습니다.** `ieee80211_frequency_to_channel`은 있지만 호출되지 않습니다.
- 블루투스 전송 데이터 입력(`Iap2SvcTransportReadDone`)을 호출하는 순정 코드가 iAP2 서버·라이브러리 밖에 없습니다. 미국판과 같은 상황이라 HMG-API 브리지가 필요합니다.
  - 순정의 SPP API는 있습니다: Broadcom `HfDeviceBTCMManager.IbtcmSppConnect` 등. PhoneProjection이 SPP 연결을, GPM이 안드로이드 오토용 SPP 수신을 씁니다.

## 5. 순정 핫스팟 설정(`WifiApConfigStore`, framework)

- 파일: `/data/misc/wifi/softap.conf`. 기능 `com.hkmc.software.security.unece`가 있으면 `/securedata/wifi/softap.conf`로 바뀌고 비밀번호가 TSM으로 암호화되는데, 이 차에는 해당 기능이 없습니다.
- 형식 3: `int 3, UTF SSID, UTF ConnectivitySSID, int authType, UTF PSK, UTF ConnectivityPSK, int channel, int channel24GHzBand, boolean is24GHzBand, UTF vendorSpecific, int apMode`
- 기본값:
  - `ConnectivitySSID`: `Kia_` + 무작위 4글자
  - 비밀번호: 무작위(특수문자 포함)
  - 5GHz 채널: `WIFI_AP_5G_CHANNEL_149`
  - `vendorSpecific`: `getDefaultCarPlayIE()`가 만든 카플레이 IE(16진 문자열)
- `NetworkManagementService.startAccessPoint`는 netd에 `softap set <if> <ssid> broadcast <ch> <sec> <key>`만 보냅니다. Java 쪽에서는 IE를 넘기는 경로가 없습니다.
- `com.hkmc.software.wifihotspot`은 순정 Wi-Fi 스택(`WifiStateMachine`, `WifiService`, Wi-Fi 설정 앱)만 검사합니다. 카플레이 쪽(DiPO, iAP2, BT)은 검사하지 않으므로 이 차에서는 켜지 않습니다.

## 6. DiPO(`com.daudio.app.dipo`)

- `i/e.isSupportWirelessCarPlay()`: `carplay_wireless` 기능 && `nP`. `nP`는 `PhoneProjection.CP_FIRST_CONNECTED` 수신 시 설정됩니다. HMG-API 훅 `dipo.utils.is_support_wireless_carplay`가 대체합니다.
- DiPO와 GPM은 `wlan0`이나 `getWifiApConfiguration`을 직접 쓰지 않습니다. GPM은 `wlan0`과 핫스팟 설정을 참조합니다(안드로이드 오토 무선용).

## 7. 라이브러리 시그니처(모드 스텁과 대조)

- Broadcom `com.broadcom.bt.jar`: `IbtcmGetHfpConnectedDevice()`, `IbtcmIsSppConnectedDevice(String)`, `IbtcmSppConnect(String)`, `IbtcmSppOutPutStreamWrite(String,byte[])`, `registerHfDeviceStatusListener(...)`, `HfDeviceStatusListener`의 3개 콜백 → **모두 일치**
- TCC `com.tcc.iap2`: `IIap2Service.Iap2SvcInit(IIap2Listener,Iap2ListenerInfo)`, `Iap2SvcTransportReadDone(byte[],int)`, `IIap2Listener.connected/disconnected/notify`, `Iap2ListenerInfo.onSetSupportType/onSetListenerName`, `Iap2NotiMsg` 접근자 → **모두 일치**

## 8. HMG-API 훅 맵

- `tools/map-car.py`(baksmali 2.5.2) 결과: 11개 앱에서 283개 지점 매핑, 68개 없음(버튼 설정·런처 등 코어 부가 기능).
- **무선 모드가 선언한 36개 지점과 코드가 이름으로 찾는 16개, 총 52개가 모두 매핑됨.**
- 수집 당시 Leafia 기본 모드가 설치돼 있었지만 앱·라이브러리·프레임워크는 원본입니다. Leafia가 바꾼 것은 `featurexml.cfg`, 권한 파일, `build.prop`입니다.

## 9. 차량 밖 검증

- 가상 루트(국내형 순정 파일, Leafia 변경 되돌림)에서 HMG-API 엔진을 실행한 결과:
  - `SystemCheck`: `ok: wireless-carplay-kr supports this unit`
  - `map`: 이 맵이 선택됨(차량 검증 전에는 훅 꺼짐 = 정상)
  - `plan`/`apply`: `featurexml.cfg` 29번째 줄만 주석 처리, `carplay_wireless.xml` 추가, 설정값 3개
  - `restore`: `featurexml.cfg`가 원본과 바이트 단위로 같아지고 권한 파일도 제거됨
- `tests/apsync-test.sh` 17항목 통과(dash, bash POSIX):
  - SSID·비밀번호 반영(특수문자 왕복 포함), 5GHz 149, 나머지 줄 유지
  - 재시작 요청, 두 번째 실행 무변경, 중복 키 정리
  - STA 모드 무시, 제거 시 원본 파일 복원, 로그 비밀번호 마스킹

## 10. 참고: 무선 ADB

`sys.usb.config=host`(adb 없음) 상태에서 adbd를 직접 띄우면 첫 연결 뒤 접속 인사(CNXN)에 응답하지 않았습니다. 수신 큐에 데이터가 쌓인 채로 멈춥니다.
HMG-API `adb` 모드처럼 `sys.usb.config=host,adb` + `persist.adb.tcp.port=5555`를 쓰는 것이 맞아 보입니다.
엔지니어링 모드의 ADB TCP 스위치(`persist.service.adb.tcp.enable`)는 `eth0`를 `192.168.0.123`으로 올립니다. 동글 AP가 `192.168.0.x` 대역이면 충돌하므로 쓰지 않습니다.

## 11. 첫 차량 시험 (0.1.0)

2026-11-07 22:04, `usb/trylog` 수집.

| 단계 | 결과 |
|---|---|
| 설치·적용 | 두 패키지 설치, 모드 적용(설정값 3개, `featurexml` 29번째 줄, 권한 파일). 차량에서 만든 맵 `probed` + 검증 통과 |
| 블루투스 | iPhone 연결, SPP 열림(`HfDeviceBTCMSppApi`, `onBTCMSppStatusChanged`) |
| 브리지 | **동작 안 함**: `mods: wireless-carplay-kr not loaded: hook point btsettings.projection_helper.open_wireless_page isn't mapped on this car (0 methods match in com.android.settings2.bluetooth.iP)` |
| 핫스팟 동기화 | **실패**: 순정 값(`Kia_xxxx`, 12자, 5GHz 149)은 읽었지만 `can't write …/hotspot.conf` → 핫스팟은 계속 `HKG_USB_Hotspot` |

원인과 0.1.1의 수정:

1. **훅 미로드**: HMG-API의 차량 탐색기(`MapProbe`)가 국내형 BtSettings에서 `projection_helper`를 `iO` 대신 `iP`로 잡아 4개 지점이 빠졌습니다(Mac에서 같은 결과 재현). 모드는 지점 하나만 빠져도 훅 전체가 꺼집니다.
   - 수정: 해당 지점을 쓰는 메뉴 기능(미국·캐나다 전용)을 모드에서 뺐습니다. 남은 35개는 차량 탐색기 결과에 모두 있습니다.
2. **동기화 실패**: Android 4.4 toolbox `mv`는 옵션을 받지 않아 `mv -f`가 실패했습니다. 백업 파일도 같은 이유로 남지 않았습니다.
   - 수정: `mv`로 바꾸고, 시험에 toolbox식 `mv`를 넣어 다시 생기면 잡히게 했습니다.
3. **인터페이스 이름**: 동글을 뺐다 꽂으면 AP가 `rtwlan0`/`rtwlan1`/`rtwlan2`로 바뀝니다(데몬 로그).
   - 수정: 3절의 1바이트 기본값 패치로 바꾸고, 브리지도 `rtwlan*` 전체를 봅니다.
4. **진단 로그 과다**: 전체 logcat이 초당 약 60KB라 11개 파일(1MB, `-n 4`인데도 10개까지 순환)에 2분 30초만 남았습니다.
   - 수정: 카플레이·iAP2·블루투스·핫스팟 태그는 전부, 나머지는 경고 이상만 남깁니다(같은 로그 기준 약 7%).

## 12. 두 번째 차량 시험 (0.1.1)

2026-11-07 22:16~22:19. iPhone에 카플레이가 잠깐 떴다가 사라졌습니다.

| 시각 | 단계 | 결과 |
|---|---|---|
| 22:16:45 | USB 핫스팟 | `Kia_xxxx`, 5GHz 149, `rtwlan0` |
| 22:17:15 | 모드·브리지 | 모드 로드, SPP 연결 → `BT_ATTACHED` → iAP2 블루투스 세션(`comp=4`) |
| 22:17:16~17 | iAP2 | 인증(`IdentificationAccepted`), **Wi-Fi 정보 전달**(`doSendAccessoryConfigurationInformation() ssid : Kia_xxxx`) |
| 22:17:19~20 | 카플레이 | `TccCarPlay_Create` → `TccCarPlay_Start`, AirPlay 서버(7000), Bonjour `_airplay._tcp`, `CarPlayControlClientStart` |
| 22:17:26 | **DiPO** | `displayConnectionError()` → `resetUSB()` → `reset Usb DolPhin isOff [true]`(`sys.usb.vbus_ctrl` off/on) → `USB_DEVICE_DETACHED` |
| 22:17:29~31 | 동글 | USB 분리 후 재인식, `rtwlan1` 생성(`link is not ready`). 데몬은 핫스팟을 다시 띄우지 않음 |
| 22:17:30~32 | 폰 프로젝션 | 순정 첫 연결 팝업 → OK(`CP_FIRST_CONNECTED`) |
| 이후 | | 카플레이 세션 없음, AirPlay 서버는 대기 상태 유지 |

원인과 0.1.2의 수정:

1. **DiPO의 USB 리셋**: 블루투스 카플레이 세션을 USB 아이폰처럼 다루는 흐름이라, 약 6초 안에 세션이 없으면 유선용 복구로 USB 전원을 껐다 켭니다(`DipoService.cv`/`F`: `sys.usb.vbus_ctrl`, `bP`/`cw`: MICOM `requestVBusOffOn()`). 미국 차는 Wi-Fi가 SDIO라 영향이 없지만, 이 차는 동글이 그 포트에 있습니다.
   - 수정: DiPO 프로세스에서 `SystemProperties.set("sys.usb.vbus_ctrl", …)`와 `ISystemService$Stub$Proxy.requestVBusOffOn()`을 동글이 있을 때만 건너뜁니다. 이름이 바뀌지 않는 API라 난독화 이름에 묶이지 않습니다.
   - DiPO는 오류 뒤에도 카플레이 인스턴스를 지우지 않았으므로(7000 대기 유지), 리셋만 막으면 됩니다.
2. **`libCarPlayCoreUtils` 패치 미적용**: 모드 Java가 패치할 라이브러리를 이름으로 요청하는데 이 라이브러리를 빠뜨렸습니다(`Dipo.start`).
   - 수정: 요청 추가.
3. **USB 핫스팟 미복구**: 동글이 2초 만에 다시 잡혀서 데몬이 분리를 감지하지 못했습니다. hostapd는 사라진 `rtwlan0`에 남았고, `rtwlan0`과 `rtwlan1`이 같은 `192.168.43.1/24`를 가졌습니다.
   - 수정: 동기화 서비스의 감시 기능이 사라진 인터페이스 주소를 지우고 재시작을 요청합니다.
4. 참고: Bonjour 검색(`BonjourBrowser_Start(…, "_carplay-ctrl._tcp", "local.", 인터페이스 0, …)`)은 모든 인터페이스를 봅니다. 인터페이스 이름 제한은 없습니다.
5. 안드로이드 오토 라이브러리 패치 요청(레시피 없음)이 매 부팅 오류를 남기던 것을 뺐습니다.

## 13. 세 번째 차량 시험 (0.1.2)

2026-11-07 22:34.

| 시각 | 결과 |
|---|---|
| 22:34:08 | USB 리셋 차단 훅 2개 설치(`sys.usb.vbus_ctrl`, `requestVBusOffOn`) |
| 22:34:45 | `libCarPlayCoreUtils.so: carplay-coreutils-usbwifi: applied`(0.1.1에서 빠졌던 패치 적용됨) |
| 22:34:46~50 | 브리지 → iAP2 인증 → Wi-Fi 정보(`Kia_xxxx`) → `TccCarPlay_Start`, AirPlay 서버·Bonjour |
| 22:34:55.6 | iPhone의 블루투스 통화(HFP) 연결이 끊겼다 다시 붙음 (카플레이로 넘어가는 동작으로 보임) |
| 22:34:56.09 | **`HANDLER_MESSAGE_CHECK_CONNECTION_ERROR` → `resetUSB()` → `reset Usb DolPhin isOff [true]`**(시작 6.0초 뒤), 22:34:56.10 동글 분리 |

원인과 0.1.3의 수정:

- **차단이 동작하지 않은 이유**: 차단 조건인 "동글 연결 여부"를 `/sys/class/net/rtwlanN/device`로 판정했는데, `usbwifi.hotspot`의 드라이버 빌드가 `SET_NETDEV_DEV`를 일부러 빼서(분리 시 안전성) 이 링크가 없습니다. 그래서 항상 "동글 없음"으로 판정했고, 조건이 거짓일 때는 로그도 남기지 않았습니다.
  - 수정: Realtek USB 드라이버(`/sys/bus/usb/drivers/rtl*`)에 묶인 USB 인터페이스(`4-1:1.0` 등)로 판정합니다. 리셋 요청은 막든 통과시키든 항상 로그를 남깁니다.
- **같은 이유로 동기화 서비스의 핫스팟 감시도 동작하지 않았습니다.**
  - 수정: 같은 드라이버 바인딩으로 동글을 판정하고, 데몬과 같은 규칙(가장 큰 ifindex의 `rtwlan`)으로 현재 인터페이스를 고릅니다. 복구할 때는 다른 `rtwlan`의 주소만 지웁니다(인터페이스는 끄지 않음).
- 로그 수집 USB: `device` 링크 대신 ifindex와 드라이버 바인딩을 기록하고, 커널 로그는 USB 허브·과전류 메시지까지 넓게 남깁니다.

## 14. 네 번째 차량 시험 (0.1.3)

2026-11-07 22:45~22:48. 사용자: "iPhone에서 `Kia_xxxx`에 붙었다 안 붙었다 하고, 직접 연결하면 비밀번호를 묻는다. 입력하니 잠시 정상 연결됐다가 곧 끊겼다."

| 시각 | 결과 |
|---|---|
| 22:45:52 | 카플레이 서버 시작 |
| 22:45:58 | `USB power reset (sys.usb.vbus_ctrl off/on) skipped` — **USB 리셋 차단 성공**, 핫스팟은 뽑을 때까지 유지 |
| 22:46:09~22:47:12 | iPhone(`..a5:cc`) 접속 → **정확히 6초 뒤 해제**를 7번 반복, WPA 인증 완료 없음 |
| 22:47:40 | 비밀번호를 직접 입력한 뒤 WPA 인증 완료, DHCP `192.168.43.12` |
| 22:47:41~48 | 헤드유닛이 Bonjour로 iPhone의 `_carplay-ctrl` 발견(`interface(rtwlan0)`) → 제어 연결 → AirPlay 접속(`fe80::…%rtwlan0`, IPv6 링크로컬 정상) → `pair-verify`(처음 보는 기기) → `pair-setup` |
| 22:47:49~ | 다른 주소(`..c2:d1`)가 "접속 후 6초 해제"를 반복하고, `..a5:cc`도 끊겼다 붙기를 반복 |
| 22:48:27 | AirPlay 연결 시간 초과(110) |

판단:

- 같은 iPhone이 **카플레이가 iAP2로 받은 설정으로는 WPA 인증에 실패**하고, 같은 비밀번호를 직접 입력하면 성공합니다.
- 직접 입력한 설정과 카플레이 설정이 같은 SSID를 두고 엇갈리며 연결이 흔들린 것으로 보입니다.
- 확인한 것: iAP2는 `ConnectivitySSID`/`ConnectivityPSK`/보안 방식 2를 보내고 채널은 보내지 않습니다(`doSendAccessoryConfigurationInformation(String,Z,String,Z,I,Z,I)`).
  - `decryptPSK`는 암호화 기능이 없으면 그대로 반환합니다.
  - `WifiConfiguration` Parcel은 `ConnectivityPSK`를 포함합니다(오프셋 @12).
  - USB 데몬(2.0.2, 저장소와 같은 해시)은 `wpa_passphrase=$AP_PASS`를 그대로 씁니다.
- 순정 비밀번호 생성기는 기호(`!"#$%&'()*+,-./:;<=>?@[\]^_{}~`)를 섞습니다. iAP2 네이티브 전송이나 iPhone 쪽에서 기호가 깨질 가능성이 가장 높다고 보고 0.1.4에서 영문·숫자로 바꿨습니다.

0.1.4의 수정:

- **동기화 서비스**: 순정 카플레이 설정을 iAP2와 같은 `IWifiManager.getWifiApConfiguration()`(바인더, root)으로 읽습니다. 파일과 다르면 기록합니다.
  - 비밀번호에 영문·숫자 외 문자가 있으면 `setWifiApConfiguration()`으로 영문·숫자 12자리(대·소문자·숫자 포함, 헷갈리는 글자 제외)로 바꿉니다.
  - 원래 값은 `/data/nemesis/backup/ev6kr.usbap.sync/projection.psk`(600)에 두고 제거 시 복원합니다. `.keeppsk` 파일로 끌 수 있습니다.
- **모드(iAP2 프로세스)**: `doSendAccessoryConfigurationInformation`에 넘어가는 값을 기록합니다. SSID, 비밀번호 길이, 기호 개수, `softap.conf`와의 일치 여부, 보안 방식, 채널만 남기고 비밀번호 자체는 남기지 않습니다.

## 15. 다섯 번째 차량 시험 (0.1.4)

**무선 카플레이 세션이 처음으로 성립했습니다.** 화면은 매우 느리고 계속 멈췄습니다.

- 인증 실패의 원인은 기호가 아니었습니다. iAP2가 보낸 비밀번호는 영문·숫자 12자였고 `softap.conf`와 같았습니다.
  - 실제 원인은 iPhone에 남아 있던 예전 Wi-Fi 프로필과 차량 프로필이었습니다. 둘 다 지운 뒤 붙었습니다.
- 세션 1 (23:08): `CarPlay session created (usb=false)`, `AirPlay session started … T=WiFi`, iAP2가 카플레이 채널(comp=5)로 넘어갔습니다.
  - 23:08:14.33 `StartScreenStream` → 14.42 `Received only SPS/PPS` → 25.74 `screen stream timeout - body` → 화면 스트림 중지.
- 헤드유닛 재부팅 (23:09:56~23:10:13): 로그에 크래시나 전원 이벤트는 없었습니다.
- 세션 2 (23:10:56, 재부팅 후): 세션은 곧바로 성립했습니다.
  - 23:11:02.75 `StartScreenStream` → 03.26 `Received only SPS/PPS` → 03.47 `screen stream timeout - body`.
  - 세션 자체는 23:11:45에 동글을 빼서 끝났습니다(`Reason=-6753`, 연결 끊김).
- 즉, 첫 화면 프레임의 본문(IDR 프레임, 수십~수백 KB)이 제때 도착하지 않습니다.
  - 작은 메시지(iAP2, SPS/PPS, 핑)는 오갑니다. 큰 연속 데이터만 막힌다는 뜻입니다.
- 두 번째 부팅의 `rtwlan0` 카운터: 받음 2358패킷, 5.08 MB, **drop 12368**.
  - 평균 2155바이트/패킷이라 A-MSDU(즉 QoS/HT)가 쓰였을 가능성이 있습니다.
  - Realtek 드라이버의 `rx_drop`은 관리 프레임(이웃 AP 비컨 등), 중복(재전송) 프레임, 순서 재정렬 탈락, 복호 실패를 모두 셉니다. 커널 backlog 초과(`netif_rx`)도 여기에 더해집니다.
  - 그래서 이 숫자만으로는 원인을 가를 수 없습니다.
- USB 패키지의 설정:
  - 드라이버는 `rtw_en_napi=0 rtw_en_gro=0`으로 올라가므로 받은 프레임이 모두 `netif_rx` 백로그(기본 1000)를 거칩니다.
  - `hostapd.conf`에는 `ieee80211n=1`만 있고 `wmm_enabled`, `ht_capab`, `ieee80211ac`가 없습니다. 쓰는 hostapd는 순정 `/system/bin/hostapd`(경로 문자열만 바꾼 사본)입니다.
  - hostapd 버전에 따라 WMM이 꺼진 채로 동작할 수 있습니다. 그러면 HT 집합 전송(A-MPDU)을 못 쓰고 HT20, 짧은 GI 없음, VHT 없음이 됩니다.

0.1.5 (진단 + 안전한 조정):

- **수신 backlog**: 서비스 시작 시 `net.core.netdev_max_backlog` 1000→5000, `netdev_budget` 300→600으로 올립니다. 처음 값을 백업하고 제거 시 되돌립니다.
- **네트워크 샘플러** (디버그 로그가 켜져 있을 때): `/data/nemesis/ev6kr.usbap.sync.netsample.txt`(+`.1`)에 기록합니다.
  - 5초마다: `rtwlan` 카운터, `softnet_stat`(2열이 backlog 초과), `snmp` Tcp/Udp, load.
  - 30초마다: 드라이버의 단말별 정보(`all_sta_info`: qos/ht/vht/집합 전송/속도, `rx_stat`·`rx_logs`의 drop 사유, `rx_signal`), `TcpExt`, 연결된 TCP의 송수신 큐와 재전송, DHCP 클라이언트로 핑(56, 1400바이트).
  - 동글은 trylog USB를 꽂을 때 빠지므로 `/proc/net/rtl*`은 동글이 꽂혀 있는 동안 서비스가 기록합니다.
- **trylog 2**: 위 파일, `net-now.txt`(softnet/snmp/netstat/sysctl), hostapd 버전과 설정(비밀번호 가림)을 모읍니다.

다음 실험 후보 (USB 패키지 `usbwifi.hotspot` 쪽, 결과를 보고 결정):

1. `hostapd.conf`에 `wmm_enabled=1` (모든 hostapd가 지원, 위험 낮음)
2. `ht_capab=[SHORT-GI-20]` → 이후 `[HT40+][SHORT-GI-40]`
   - 드라이버가 알리지 않는 능력을 적으면 hostapd가 시작하지 않으므로 하나씩 시험합니다.
3. `rtw_en_napi=1 rtw_en_gro=1`. `softnet_stat` 2열이 늘 때만 해당합니다.
4. `ieee80211ac=1` + VHT80. 순정 hostapd가 `CONFIG_IEEE80211AC` 없이 빌드됐으면 알 수 없는 항목으로 시작이 실패하므로 버전을 먼저 확인합니다.

0.1.6: 업데이트할 때 핫스팟 이름이 바뀌지 않게 했습니다.

- NEMESIS는 업데이트할 때 옛 버전의 `preuninstall`을 실행합니다. 그 스크립트가 USB 패키지 원래 SSID(`HKG_USB_Hotspot`)를 되돌리고, 새 버전의 `postinstall`이 곧바로 `Kia_…`로 다시 바꿨습니다.
  - 그 결과 핫스팟이 두 번 재시작했고, iPhone 목록에 두 이름이 함께 보였습니다.
- 이제 `preuninstall`은 새 버전이 `/data/local/tmp/nemesis/stage/<id>/NEMESIS.data`에 풀려 있으면 업데이트로 봅니다.
  - 업데이트로 보면 핫스팟 설정, 비밀번호, `net.core` 값, 백업, 플래그를 그대로 둡니다.
  - NEMESIS가 훅에 업데이트 여부를 따로 알려주지 않아서 이 방법을 씁니다.
- 0.1.5에서 0.1.6으로 올릴 때는 옛 0.1.5 스크립트가 돌기 때문에 한 번 더 바뀝니다. 이후 업데이트부터 적용됩니다.

## 16. 여섯 번째 차량 시험 (0.1.6, 23:45)

세션은 이번에도 성립했지만(`T=WiFi`, 66초), 결과는 같았습니다.

- 23:45:40.77 화면 스트림 시작 → 41.30 `Received only SPS/PPS` → 41.55 `screen stream timeout - body` → 화면 중지.
- 오디오(UDP)도 늦게 도착했습니다. 늦은 패킷 폐기가 최대 1020 ms였고, 세션 종료 시 `88 lost, 53 late`가 기록됐습니다.

샘플러(0.1.5)로 원인의 범위가 좁혀졌습니다.

| 항목 | 값 | 뜻 |
| --- | --- | --- |
| `softnet_stat` 2열 (커널 backlog 초과) | 0 | 커널 대기열은 원인이 아님 |
| iPhone 연결 상태 (`all_sta_info`) | `qos_en=1 ht_en=1`, A-MPDU 사용, HT20, 짧은 GI 없음, VHT 없음 | WMM·HT는 이미 켜져 있음 (hostapd v2.6-devel이 HT와 함께 WMM을 켬) |
| 신호 (`rx_signal`) | -34 ~ -37 dBm | 매우 강함 |
| iPhone → 동글 속도 (`sta_tp_info`, `rx_per_rate_cnt`) | 대부분 **MCS0** (75798건), 다음이 MCS8 (22040건) | 신호가 강한데도 가장 낮은 속도 |
| 받은 데이터 프레임 / 중복 / 재정렬 창보다 오래된 프레임 | 20921 / **2972** / **16528** | iPhone이 이미 받은 프레임을 계속 다시 보냄 |
| 동글 → iPhone 재전송 (`tx_stat`) | 1499건 중 retry 1244, 실패 89 | 반대 방향도 재전송이 많음 |
| 다른 단말 (`fa:af:…`, 같은 핫스팟) | 받은 503 / 중복 1307 | iPhone만의 문제가 아님 |
| 핑 (세션 중, iPhone) | 평균 1.2초, 최대 1.9초 | 링크 전체가 밀려 있음 |
| 실효 수신량 (`rtwlan0`) | 1분 남짓에 9.6 MB (약 1 Mbps) | |
| 세션 중 TCP | `192.168.43.1:6030` ← iPhone, 수신 큐 203 KB | 화면 스트림이 멈춘 뒤 읽히지 않은 영상 |

해석:

- 단말이 이미 받은 프레임을 계속 다시 보낸다는 것은 **동글의 ack/block ack가 단말에 닿지 않는다**는 뜻입니다. 두 단말 모두 그렇습니다.
- 그래서 iPhone은 속도를 최저(MCS0)로 내리고 같은 프레임을 여러 번 보냅니다. 실효 속도가 약 1 Mbps, 지연이 1초 이상이 됩니다.
- 화면의 첫 IDR 프레임(수십~수백 KB)이 TCC 수신부의 짧은 대기시간 안에 오지 못해 화면 스트림이 끊깁니다.
- 원인 후보:
  - 동글의 A-MPDU block ack 처리 (드라이버 cilynx rtl88x2bu v5.8.7.1)
  - 채널 149(5.8 GHz 대역)와 국가코드 미설정(`chplan 0x7F`, `country unspecified`)에 따른 송신 설정
  - 동글 송신부 자체 (전원, 안테나)

0.1.7:

- **block ack 끄기 (기본값, 실험)**: 동글 드라이버의 `/proc/net/rtl88x2bu/rtwlanN/rx_ampdu`에 `0`을 써서 iPhone의 A-MPDU 세션을 받지 않게 합니다.
  - 이 드라이버의 `rtw_rx_ampdu_apply`는 AP 모드에서 연결된 단말에도 바로 적용됩니다.
  - 3초마다 확인하므로 동글을 다시 꽂아도 다시 적용됩니다. 제거 시 `255`(드라이버 자동)로 되돌립니다.
  - 집합 전송이 없어도 HT20 최대 속도에서 20~40 Mbps가 나와 카플레이(5~15 Mbps)에는 충분합니다.
- **조정 파일** `/data/nemesis/ev6kr.usbap.sync.tune`:
  - 항목: `rx_ampdu=0|auto`, `channel=36…48|149…165`, `country=KR`
  - trylog 스틱의 `EV6KR-TUNE.txt`가 이 파일로 복사되고, `EV6KR-TUNE-RESET`이 있으면 기본값으로 돌아갑니다.
- **버그 수정**:
  - `/proc/sys` 값을 `read`로 읽어 첫 바이트만 백업됐습니다(1000 → "1", 300 → "3"). 이제 `cat`으로 읽습니다.
    - 값이 이상하면 제거 시 커널 기본값으로 되돌립니다.
    - 0.1.5에서 0.1.6으로 업데이트할 때 옛 `preuninstall`이 잠깐 1과 3을 썼습니다. 0.1.6 서비스가 바로 5000/600으로 다시 썼고, 재부팅하면 어차피 초기화됩니다.
  - 샘플러 핑은 ARP에 있는 단말로 보내고 요약 줄을 온전히 남깁니다.
  - trylog는 모바일 데이터 DHCP 임대 파일(바이너리)을 더 이상 모으지 않습니다.

다음 단계:

- block ack를 꺼서 MCS가 오르고 중복이 줄면 원인이 확정됩니다.
- 그대로면 `channel=36` → `country=KR` 순서로 시험합니다.
- 그래도 그대로면 동글(칩·드라이버)의 AP 모드 한계입니다. RTL8851BU 등 다른 동글을 검토합니다.

### 동글 드라이버 빌드 검토 (usbwifi.hotspot, 2026-11-08)

- 소스: `cilynx/rtl88x2bu` v5.8.7.1 (2019, 지금은 유지보수되지 않음). 펌웨어와 RF 보정 코드가 드라이버에 들어 있으므로 이것도 2019년 것입니다.
  - 후속인 `morrownr/88x2bu`(v5.13.x)가 유지되고 있지만, 지원 커널이 높아서 3.18용 빌드는 따로 손봐야 합니다.
- 커널: 차량의 커널 설정(`config_tcc803x.txt`: HZ=100, SMP, PREEMPT, DEBUG_SPINLOCK)을 그대로 써서 kernel.org의 3.18.24 소스로 빌드합니다.
  - Telechips/Android 소스가 아니므로 cfg80211·네트워크 구조체를 바꾼 패치가 있다면 어긋날 수 있습니다.
  - 지금까지 본 값(SSID, 채널, HT, WMM, 단말 정보)은 모두 정상이었습니다.
- HKG 패치: 핫플러그 안전, DHCP 포트 변환(67↔1067), 초기화 오류 전달, `SET_NETDEV_DEV` 제거, NAPI/GRO 기본 끔.
  - ack, 집합 전송, 속도, 송신 전력 경로는 건드리지 않습니다.
  - 커널 수신 대기열 초과가 0이었으므로 NAPI/GRO를 끈 것은 이번 증상과 무관합니다.
- 송신 전력 제한표: Makefile 기본값 `CONFIG_TXPWR_LIMIT_EN = n`이라 국가별 제한은 적용되지 않습니다. 채널 149라서 전력이 깎였을 가능성은 낮습니다.
- 증상은 무선 구간의 ack 손실입니다. ack는 칩의 하드웨어와 펌웨어가 만들므로, 드라이버가 영향을 준다면 펌웨어 버전, RF 보정, 집합 전송 설정을 통해서입니다.
  - 0.1.7의 샘플러가 `ver_info`, `drv_cfg`, `fw_info`, `target_tx_power`, `tx_power_by_rate`를 한 번씩 기록합니다.
  - RTL8831BU(`fofajardo/rtl8851bu` v1.19.10, 2024)는 이미 3.18용으로 빌드되어 있습니다. 칩, 펌웨어, 드라이버 계열이 모두 달라 가장 쉬운 비교 시험입니다.

### 동글 드라이버 v5.13.1 빌드 (2026-11-08)

- 원본: `morrownr/88x2bu-20210702` @ `418d71cc` (v5.13.1)
- 같은 Gen5W 패치를 옮겨서 3.18.24-tcc / GCC 4.7로 빌드했습니다. 경고 0, `vermagic` 일치, 데몬 인자와 USB ID도 모두 있습니다.
- 이 시험 빌드는 작성자의 로컬 작업으로만 했고 공개하지 않았습니다. 같은 v5.13.1을 우리 패치로 빌드하는 방법은 [driver/](../driver/)에 있습니다(GPL-2.0, usbwifi.hotspot 코드 미사용). 이 시험은 21절의 `drv_cfg` 문제 뒤 중단했고, 지금 구성은 usbwifi.hotspot 자체 드라이버(v5.8.7.1)를 씁니다.
- 시험은 기존 모듈을 그대로 두고 `modules/88x2bu_tcc803x.ko`를 추가하는 방식입니다. 지우면 원래대로 돌아갑니다.
- 새로 찾은 위험: v5.13.1의 ethtool `get_drvinfo`가 부모 장치 없는 wiphy를 그대로 따라가 패닉이 날 수 있습니다. 핫언플러그 패치로 `set_wiphy_dev()`를 뺐기 때문입니다. NULL 가드를 넣었습니다.
- 0.1.7의 trylog는 동작 중인 드라이버 버전(`/sys/module/88x2bu/version`)과 `insmod.log`를 기록합니다.

## 17. 일곱 번째 차량 시험 (0.1.7 + 드라이버 v5.13.1, 2026-11-08 08:07)

- 새 드라이버 `v5.13.1-20-gbd7c7eb9d`가 정상으로 올라왔고, 핫스팟과 세션도 성립했습니다(`T=WiFi`, 63초). 동글을 뺄 때 커널은 멈추지 않았습니다(`hal_init fail` 로그만 남음).
- 결과는 같았습니다. 08:07:39 시간 동기화 UDP가 3초 동안 응답 없음 → 42.37 화면 스트림 시작 → 42.63 `screen stream timeout - body`(0.26초) → 화면 스트림이 다시 시작되지 않음 → 08:08:36 iPhone이 연결을 끊음(`Time Sync RTT 4/844/72 ms`).
- 화면 스트림이 멈춘 뒤에도 포트 6030 수신 큐에 59 KB가 쌓였습니다. iPhone은 영상을 보내지만, 너무 늦게 도착합니다.

| 항목 | 6차 (v5.8.7.1, block ack 자동) | 7차 (v5.13.1, block ack 끔) |
| --- | --- | --- |
| 신호 (`rx_signal`) | -33 ~ -37 dBm | -25 ~ -43 dBm |
| iPhone → 동글 속도 | 대부분 MCS0 | 대부분 OFDM 6M, 가끔 MCS7/MCS15 |
| 받은 데이터 / 중복 | 20921 / 2972 (14%) | 8789 / 1269 (14%), 5087 / 359 (7%) |
| 재정렬 창보다 오래된 프레임 | 16528 | 0 (block ack를 껐으므로) |
| 중복 관리 프레임 | 263 | 2723 |
| 동글 → iPhone (`tx_stat`) | 1499건, retry 83%, 실패 6% | 4229건, retry 60%, 실패 6% |
| 실효 처리량 (`sta_tp_info`) | 242 ~ 622 kbit/s | 57 ~ 137 kbit/s |
| 핑 (iPhone) | 0% 손실, 평균 1.2초 | 0% ~ 93% 손실, 평균 7 ms ~ 1초 |

- 두 번째 Apple 기기(`fa:af:…`, 1x1, 무작위 MAC. Apple Watch로 보임)는 연결 중에 동글이 보낸 `EAPOL 1/4`를 네 번 연속 받지 못했고, deauth와 재연결을 반복했습니다.
- 해석:
  - 드라이버 세대(2019 → 2021), 펌웨어, block ack 설정을 모두 바꿨는데 같은 패턴입니다. **동글은 잘 듣는데 동글이 보내는 것이 상대에게 잘 닿지 않습니다.**
  - block ack를 끄면 프레임마다 ack가 필요해서 더 느려졌습니다. 0.1.8에서 드라이버 자동으로 되돌립니다.
  - BT 공존은 꺼져 있습니다(efuse `0xC1=0x01`, 3~5비트가 1이 아님). RFE type 3, 2T2R입니다.
  - 드라이버는 1스트림 프레임(ack, 관리 프레임, 레거시와 MCS0-7 데이터)을 **안테나 경로 A 하나로만** 보냅니다(`txpath_1ss:0x1`, `CONFIG_PATH_DIVERSITY`, 레지스터 `0x93c[31:20]=0x001`). 받을 때는 두 경로를 합칩니다.
  - 그래서 경로 A의 안테나나 연결이 약하면 수신은 멀쩡하고 송신만 나쁜 지금 증상과 맞습니다.
  - 또 하나의 후보는 USB 전원입니다. 2경로 송신 전류에 헤드유닛 포트 전압이 처지면 송신만 일그러집니다. 다만 짧은 프레임(EAPOL, 56바이트 핑)도 긴 프레임만큼 실패해서 가능성은 더 낮습니다.

0.1.8:

- block ack: 기본값을 드라이버 자동으로 되돌렸습니다(`rx_ampdu=auto`).
- **송신 경로 시험 (기본값 `txpath=cycle`)**:
  - v5.13.1 드라이버의 phydm 명령 `odm/cmd`의 `trxpath 1 3 3 <1|2|3>`으로 1스트림 프레임을 경로 A, B, 양쪽으로 바꿉니다.
  - 이 명령은 드라이버의 채널·대역폭·송신 전력 설정을 잠그므로, 바로 `trxpath 0`으로 풉니다. 경로 설정은 드라이버가 무선부를 다시 초기화할 때까지 유지됩니다.
  - 매번 `read_reg`로 `0x93c`를 읽어 확인하고, 드라이버가 되돌렸으면 다시 적용합니다.
  - 핫스팟에 iPhone이 보이면 A → B → 양쪽을 약 21초씩 3바퀴 돌립니다. 각 단계 끝에 iPhone에 핑(1000바이트 8개, 최대 3초)을 보내고 `tx_stat`를 기록합니다. netsample에는 phydm `bbinfo`(경로별 RSSI·SNR·EVM·CFO)를 남깁니다.
  - 끝나면 응답이 가장 많은 경로를 유지합니다(동점이면 드라이버 기본인 A). 동글을 다시 꽂으면 처음부터 다시 합니다.
  - 기록은 `apsync.log`의 `dongle TX path …` 줄입니다.
  - 구형 드라이버(v5.8.7.1)는 이 명령의 넷째 값을 다르게 해석하므로, `trxpath -h` 도움말로 확인한 뒤 v5.13.1에서만 씁니다.
- **송신 전력 (`txpower=1..6`)**: `tpc_settings`에 `1 <mB>`를 써서 모든 속도를 그만큼 낮춥니다. USB 전원 가설을 시험할 때 씁니다. 0이면 드라이버 값입니다.
- 조정 파일 항목: `rx_ampdu`, `channel`, `country`, `txpath=cycle|a|b|ab|driver`, `txpower=0..6`.

다음 단계:

- 한 경로(B 또는 양쪽)만 핑 응답이 뚜렷하게 많으면 → 경로 A 쪽 안테나나 연결 문제입니다. 그 경로를 고정하고 화면이 나오는지 봅니다.
- 세 경로가 모두 나쁘면 → `txpower=6`으로 전원 가설을 보고, 이어서 외부 전원 USB 허브, 다른 동글(RTL8831BU) 순서로 봅니다.
- 집에서 같은 동글을 PC에 꽂아 AP로 쓰고 iPhone으로 속도를 재 보면, 동글 문제와 차량 환경 문제를 바로 가를 수 있습니다.

## 18. 독립 구성: usbwifi.hotspot 없이 (2026-11-08)

기존 구성은 제3자 패키지 usbwifi.hotspot(GRT47/HKG_5W_USB_Wlan)이 드라이버, hostapd, DHCP를 맡고, 우리 apsync가 그 설정 파일을 고쳐서 재시작시키는 방식이었습니다. 이 방식에는 다음 문제가 있었습니다.

- usbwifi.hotspot은 GitHub에서 스스로 업데이트합니다. 6차 시험 직전(11-07 23:43)에도 v2.0.2로 바뀌었습니다.
- 설정 동기화, 강제 재시작, 데몬 감시 같은 우회 코드가 필요했습니다.
- LTE 공유가 켜져 있어 iPhone이 동글 링크로 인터넷을 쓸 수 있었습니다.
- 그 저장소에는 라이선스 파일이 없어서 코드를 가져다 쓸 수 없습니다.

HMG-API 모드는 root 서비스(`"services"`, 부팅 시 시작, 감시·재시작)와 방화벽 규칙(`"network"`)을 선언할 수 있습니다. 그래서 핫스팟을 모드 하나로 옮겼습니다.

- **`usb-hotspot-kr` 0.1.0** ([hotspot/](../hotspot/)): 드라이버 적재, 순정 hostapd(설정은 `softap.conf`에서 바로), 순정 dnsmasq(DHCP만, 67번 포트), 정책 라우팅 테이블 경로, 동글 분리·재연결 감시를 맡습니다.
  - 진단·튜닝 코드는 apsync에서 [shared/rtwlan.sh](../shared/rtwlan.sh)로 옮겨 두 구성이 함께 씁니다. apsync 소스는 0.1.9로 올렸고 동작은 0.1.8과 같습니다(빌드하지 않음).
  - usbwifi.hotspot이 설치돼 있으면 꺼져 있고, 다른 `88x2bu`가 올라와 있으면 재부팅을 안내합니다.
- **드라이버** ([driver/](../driver/), GPL-2.0): morrownr v5.13.1 + 새로 작성한 수정(AOA용 usbfs 차단, 뽑힌 동글 먼저 표시, ethtool NULL 가드, 빌드 옵션).
  - 넷디바이스는 정상적으로 등록·해제합니다. 그래서 재연결 때 인터페이스 이름이 늘지 않습니다(usbwifi.hotspot은 해제하지 않아 `rtwlan1`, `rtwlan2`…로 늘었음).
  - DHCP 포트 변환은 없습니다.
  - 빌드 결과: vermagic 일치, 경고 0, USB ID 32개(`0bda:b812` 포함).
- **카플레이 모드 0.1.6**: 두 구성의 hostapd pid를 모두 봅니다. 기존 구성에서도 그대로 동작합니다.
- **trylog 4판**: 독립 구성의 로그, 커널 설정(`/proc/config.gz`), `ip rule`, UDP 소켓, `iptables -S`를 모읍니다.
- **차량 밖 시험**
  - `tests/hotspot-test.sh` 17개, `tests/apsync-test.sh` 47개가 sh·dash·mksh에서 통과합니다.
  - HMG-API의 스크립트 검사(차량 명령 목록)를 통과했습니다.
  - HMG-API 엔진이 서비스 정의를 받아들였습니다. 방화벽 규칙은 `allow_network` 없이는 빠진다는 경고가 나옵니다.

차에서 확인할 것:
- 동글을 뺄 때 커널이 버티는지
- dnsmasq가 67번 포트에서 동작하는지
- 순정 방화벽이 `rtwlan`을 막는지(막으면 `allow_network` 필요)
- 이 드라이버를 지금 커널 설정(HKG 저장소의 `config_tcc803x.txt`)으로 빌드했으므로, 차에서 받은 `/proc/config.gz`로 다시 빌드해 비교할 것

## 19. 여덟 번째 차량 시험 (0.1.8, 독립 구성 0.1.0, 2026-11-08 12:57~13:12)

**0.1.8: 재부팅 반복**
- 12:57:19에 0.1.7 → 0.1.8 업데이트가 설치됐습니다. 12:57:37에 재부팅됐는데, NEMESIS 대화상자 직후라 사용자 재부팅일 수 있습니다.
- 이어서 12:57:45, 12:58:30, 12:59:15에 부팅했고, 앞의 두 번은 30~45초 만에 기록 없이 끊겼습니다.
  - 두 번 모두 핫스팟이 뜨고(usbwifi.hotspot, v5.13.1 드라이버) iPhone이 자동으로 붙어 카플레이 트래픽이 시작된 직후였습니다. 세 번째 부팅 기준으로 12:58:48 핫스팟, 12:58:50~55 TCP 연결 12회, 12:59:00 트래픽 멈춤, 곧 끊김.
  - 차량 커널은 `PANIC_TIMEOUT=5`(패닉 5초 뒤 재부팅)입니다.
- 0.1.7과 다른 점은 **block ack 기본값(0 → 자동)**뿐이었습니다. 송신 경로 시험은 아래 버그로 한 번도 돌지 않았습니다.
  - 0.1.7(block ack 거부)에서는 같은 드라이버가 몇 시간 동안 멀쩡했습니다.
  - 결론: **v5.13.1 드라이버는 AP 모드에서 iPhone의 A-MPDU(block ack) 수신이 시작되면 커널을 죽입니다.** 패닉 메시지는 아직 없습니다. 차량 커널에 `PSTORE_RAM`/`PSTORE_CONSOLE`이 있으므로 trylog 5판이 다음부터 이전 부팅의 커널 로그를 가져옵니다.
- 2분이 안 된 부팅이 3번 이어져 **HMG-API의 부팅 보호 장치**(zygote 래퍼, `hook/starts` ≥ 3)가 훅을 껐습니다.
  - 13:11 부팅의 logcat에는 HMG-API 기록이 하나도 없습니다. 카플레이 모드가 동작하지 않은 원인입니다.
  - 되돌리는 방법은 `/data/hmgapi/hook/starts`를 0으로 쓰는 것입니다(HMG-API Troubleshooting 문서).
- 송신 경로 시험 버그: `trxpath -h` 끝의 줄바꿈 때문에 phydm이 `-h`를 인식하지 못해 기능 확인이 늘 실패했습니다. phydm은 한 단어짜리 명령에서만 줄바꿈을 지웁니다.

**독립 구성 0.1.0 (13:00 설치, 13:11 부팅)**
- HMG-API 서비스는 돌았습니다(`EV6KR-USBAP: waiting for a USB Wi-Fi dongle`).
- 우리 드라이버는 부팅 11초에 올라갔지만, 동글은 9초에 이미 인식돼 있었습니다. 그 사이 동글이 응답하지 않게 됐습니다(`Chip id is undefined`, `halmac_init_adapter fail`). 그래서 인터페이스가 없었습니다.
  - usbwifi.hotspot은 부팅 4초에 드라이버를 먼저 올려 두고, 동글이 나타나는 순간 잡게 합니다(AOA 탐색보다 먼저).
- 동글을 뺄 때 커널은 멈추지 않았습니다(`USB disconnect` 뒤 정상).

**고친 것**
- 드라이버(patch 5): RX A-MPDU를 처음부터 거부합니다. srcversion `FA9124C6624C40A5191D5B2`.
- 공통 코드: `rx_ampdu=0` 기본값으로 되돌림, 송신 경로 시험은 `txpath=cycle`일 때만, `trxpath -h`는 줄바꿈 없이 보냄.
- usb-hotspot-kr 0.1.1
  - `start: boot`로 바꾸고 서비스 시작과 동시에 드라이버를 올립니다(동글보다 먼저).
  - 동글이 꽂혔는데 드라이버가 못 잡으면 약 12초 뒤 한 번 다시 붙이고, 그래도 안 되면 동글을 다시 꽂으라고 남깁니다.
  - hostapd 전에 A-MPDU 거부를 적용합니다.
  - 부팅 보호 장치가 걸려 있으면 로그에 남깁니다.
- apsync 0.1.9(기존 구성 예비용): block ack 거부(0.1.7과 같음), 송신 경로 시험은 선택.
- trylog 5판: 이전 부팅 커널 로그(pstore, last_kmsg), 훅 상태(`hook/starts`, `hmgapi-hook` dmesg), `EV6KR-HOOKS-RESET`으로 부팅 보호 장치 초기화.

## 20. 아홉 번째 수집 (독립 구성 0.1.1, 2026-11-08 13:38~13:41)

- 0.1.1의 서비스는 부팅 3초에 드라이버를 먼저 올렸습니다(의도대로). 동글이 나타나자 드라이버가 잡았고, 안드로이드 오토(GalReceiver)의 AOA 요청은 `startAccessory -ret:-9`로 거부됐습니다.
- **hostapd가 한 번도 뜨지 못했습니다**: `Could not open configuration file ... for reading`, `Could not open entropy file ... for writing`.
  - 순정 hostapd는 시작 직후 `wifi`(AID_WIFI 1010)로 권한을 낮춥니다. 설정 파일을 root 전용(600)으로 만든 것이 원인입니다.
  - 0.1.2: 설정 파일, entropy 파일, ctrl 폴더를 1010 소유로 바꿨습니다(설정 파일은 여전히 600).
- dnsmasq는 기록이 없었습니다. 디버그 logcat이 `dnsmasq` 태그의 정보 메시지를 거르고 있었기 때문입니다(`*:W`). 0.1.2부터 `dnsmasq:V`로 남깁니다.
- 마지막 부팅은 13:41:07 직후, 가동 35초 만에 끝났습니다. 핫스팟이 없어서 트래픽도 없었습니다. 새 부팅에서 스틱이 가동 14초에 인식된 것을 보면 **동글을 뽑는 순간 커널이 죽었을** 가능성이 큽니다.
  - 우리 드라이버는 뺄 때 넷디바이스를 정상 해제합니다. usbwifi.hotspot 빌드는 이 경로의 패닉을 막으려고 해제를 건너뛰는 방식이었습니다.
  - 13:11 부팅에서는 동글 시작이 실패한 상태(드라이버가 잡지 않음)였고, 그때 뽑았을 때는 멀쩡했습니다.
  - 확정하려면 패닉 로그가 필요합니다. pstore와 `/proc/last_kmsg`는 비어 있었습니다. 순정 BootReceiver가 이전 부팅 커널 로그를 DropBox(`SYSTEM_LAST_KMSG`, `APANIC_CONSOLE`)에 넣으므로 trylog 6판이 거기서 가져옵니다.
- 13:00~13:11 사이 0.1.0의 부팅 다섯 번은 핫스팟·인터페이스가 없던 상태였습니다. 사용자 재부팅이었는지는 로그로 가릴 수 없습니다.
- 부팅 보호 장치는 `starts` 10에서 0으로 초기화됐습니다.
- trylog 5판의 dmesg 필터에 커널 명령줄(차량 시리얼 번호 포함)이 섞였습니다. 6판에서 빼고, 수집하는 모든 커널 로그에서 `serialno`, `command line`, `SerialNumber` 줄을 거릅니다.

## 21. 재부팅의 진짜 원인: 샘플러의 `drv_cfg` 읽기 (2026-11-08 14:00)

- 독립 구성 0.1.1과 0.1.2의 재부팅 4번, 그리고 0.1.8의 재부팅 반복 모두 **서비스 시작 또는 인터페이스 생성 약 30초 뒤**였습니다. netsample이 처음으로 드라이버 `/proc` 항목을 한꺼번에 읽는 시점입니다.
  - 핫스팟이 없고 트래픽도 없던 부팅에서도 같았습니다.
- 각 부팅의 netsample 기록은 `-- /proc/net/rtl88x2bu/ver_info`(내용 한 줄), `-- /proc/net/rtl88x2bu/drv_cfg`(머리줄)에서 끊깁니다. **`drv_cfg`를 읽는 도중 커널이 죽었습니다.**
  - 드라이버 빌드(HKG의 v5.13.1 포팅, 우리 빌드)와 상관없이 같았습니다.
- 차에서 몇 시간 동안 멀쩡하던 0.1.7은 이 읽기가 들어가기 전 빌드였습니다(7차 시험 netsample에 `ver_info`/`drv_cfg`가 없음). 그 뒤 v5.13.1 작업 중 샘플러에 드라이버 단위 항목을 넣고 dist의 0.1.7을 같은 번호로 다시 빌드했습니다. 그래서 dist의 0.1.7을 다시 설치하자 재부팅이 계속됐습니다.
- 19절의 "A-MPDU 수신이 커널을 죽인다"는 판단은 근거가 약해졌습니다. 0.1.8의 재부팅도 같은 첫 샘플링 시점이었습니다. 다만 그 판단으로 넣은 block ack 거부 설정은 0.1.7(정상 동작)과 같은 상태라 그대로 둡니다.
- 독립 구성의 남은 문제: hostapd가 `Could not set channel for kernel driver`로 실패했고, 한 부팅에서는 안드로이드 오토의 AOA 요청이 동글에 실제로 들어갔습니다(usbwifi 빌드에서는 늘 즉시 거부됨). 그래서 보류합니다.

0.1.9 (기존 구성)
- 샘플러는 차에서 이미 무사히 읽힌 항목만 읽습니다(6차·7차 기록). 드라이버 버전은 `/sys/module`에서 읽고, `drv_cfg`·`ver_info`·`tx_power_by_rate`·`rx_logs`·`tx_logs`는 읽지 않습니다.
- block ack 거부(0.1.7과 같음). 송신 경로 기능은 조정 파일에서 켜지 않으면 phydm 명령을 하나도 보내지 않습니다.
- trylog 7판: DropBox의 부팅 기록(약 1,800개)을 더 이상 복사하지 않습니다. 6판이 몇 분씩 걸린 원인이었습니다.
- `usb/driver-reset/`: usbwifi.hotspot의 드라이버 덮어쓰기 파일(`modules/88x2bu_<platform>.ko`)을 지워 패키지 원래 드라이버(v5.8.7.1)로 되돌리고, 지금 올라와 있는 드라이버를 보고합니다.
- `drv_cfg`를 읽는 이전 빌드(apsync 0.1.7·0.1.8과 그 묶음, usb-hotspot-kr 0.1.0~0.1.2)는 `dist/withdrawn/`으로 옮겼습니다.

## 22. 열 번째 수집 (0.1.9, usbwifi 원래 드라이버, 2026-11-08 14:17): 검은 화면의 원인

- 재부팅은 없어졌고, HMG-API 훅이 켜졌으며(`hooks on, start 1`), 드라이버는 usbwifi.hotspot의 v5.8.7.1입니다.
- 14:17:35 무선 세션 성립(`T=WiFi`, IPv4 192.168.43.12) → 14:17:42.49 화면 스트림 시작 → **42.72 `screen stream timeout - body`(0.23초)** → 화면 중지(검은 화면) → 14:18:24 HTTP 읽기 시간 초과로 세션 종료.
- 링크는 이전보다 좋았습니다. 핑 손실 0%, 평균 3~42ms, 신호 -27dBm.
- **원인**(`libCarPlayCore.so`, `AirPlayReceiverSessionScreen_ProcessFrames`):
  - 프레임마다 헤더(128바이트)와 본문을 NetSocket으로 읽을 때 시간 인자로 특수값 `-65536`(`movs r7,#0; movt r7,#0xffff`, 0x1483a/0x14840)을 넘깁니다.
  - TCC의 `NetSocket_Wait`(`libCarPlayCoreUtils.so` 0x4b9e0)는 이 값을 **200ms**(`tv_usec 0x30d40`)로 바꿉니다.
  - 그래서 한 프레임을 받는 도중 200ms만 데이터가 끊겨도 `kTimeoutErr` → `screen stream timeout - body` → 화면 스트림을 멈춥니다.
  - 유선 USB에서는 이런 끊김이 없지만, Wi-Fi에서는 재전송 한 번이면 넘습니다(리눅스 TCP 최소 RTO 200ms).
- **모드 0.1.7**
  - 레시피 `carplay-core-screen-timeout`: `movs r7,#5; movt r7,#0`으로 바꿔 화면 프레임 읽기가 최대 5초를 기다리게 합니다.
  - HMG-API `lpatch`로 확인했습니다. 순정 `ef49c09b…`은 PATCHABLE, 적용 결과 `d7fe644a…`는 APPLIED.
  - USB 리셋 가드도 고쳤습니다. 14:17:16 DiPO의 VBUS 리셋이 아직 드라이버에 잡히기 전인 동글을 끊었기 때문에, 이제는 USB ID(RTL8812BU/8822BU/8831BU)만 보여도 리셋을 막습니다.
- 기대: 화면이 나오되, 링크 속도만큼 느리거나 끊길 수 있습니다. 링크 자체(동글 송신 쪽 손실)는 여전히 다음 과제입니다.

## 23. 열한 번째 수집 (모드 0.1.7, 2026-11-08 14:21~14:30): 화면이 나오다가 멈춤

- 화면은 나왔지만 끊기다가 멈췄고, 음악은 계속 나왔습니다.
- 세 세션 모두 화면이 20초, 1.7초, 7초 나온 뒤 `screen stream timeout - body`로 멈췄고 다시 시작되지 않았습니다. 세션(오디오)은 135초, 259초 이어졌습니다.
- **0.1.7의 화면 대기 패치는 적용되지 않았습니다.**
  - HMG-API는 라이브러리 하나에 적힌 레시피 가운데 그 빌드에 맞는 **첫 번째 하나만** 적용합니다(`ModContext.nativePatch`).
  - `carplay-core-wifi`의 `native ef49c09b…` 줄(국내형 v039은 Wi-Fi 세션을 원래 받음)이 먼저 맞아서, 뒤에 둔 `carplay-core-screen-timeout`은 실행되지 않았습니다.
  - 0.1.8에서 순서를 바꿨고, 0.1.7은 `dist/withdrawn/`으로 옮겼습니다.
- 그래서 "멈춤"은 이번에도 200ms 대기 때문이었습니다. 화면이 나오던 동안의 수신 속도는 5초 평균 0.6~3Mbit/s였고, iPhone은 MCS14~15로 보냈습니다. "끊김"은 이 처리량 탓으로 봅니다.
- 다음 실험(한 번에 하나씩)
  1. 모드 0.1.8: 멈춤이 사라지는지
  2. `rx_ampdu=auto`: v5.8.7.1 드라이버에서는 6차 시험 때 이 상태로 문제가 없었습니다. 0.1.8의 재부팅은 `drv_cfg` 읽기 탓이었습니다.
  3. 채널·대역폭: usbwifi.hotspot의 hostapd 설정은 HT20뿐입니다.
  4. 다른 동글(RTL8831BU 등)

## 24. 열두 번째 수집 (모드 0.1.8, 2026-11-08 15:05~17:33): 화면은 버티고, 링크가 끊김

- **화면 대기 패치가 적용됐습니다.** 부팅마다 `native patch libCarPlayCore.so: carplay-core-screen-timeout: applied`가 찍혔습니다.
- 사용자 관찰: 몇 초 되다가 끊김.

### 첫 시도 (15:08, block ack 끔)
- 15:08:02 세션 시작, 15:08:08 화면 시작.
- 15:08:13 iPhone이 연결된 상태에서 다시 접속(재결합)을 요청했습니다. hostapd의 4-way handshake가 4초 안에 끝나지 않아 15:08:17에 끊겼고, 15:08:19에 다시 붙었습니다.
- 다시 붙는 사이 iPhone이 AirPlay 연결을 끊어(ECONNRESET), 세션이 17초(화면 11초) 만에 끝났습니다.
- 15:07~15:09 동안 iPhone은 25~35초마다 재결합했습니다. 다른 Apple 기기(임의 MAC)도 같은 핫스팟에 붙었습니다.
- 재결합과 handshake 실패는 iPhone이 동글의 beacon·EAPOL을 놓친다는 뜻입니다(17절과 같은 송신 손실).

### 둘째 시도 (16:23, block ack 켬: 15:09에 스틱으로 `rx_ampdu=auto`)
- iPhone은 16:22:24에 붙어 16:31까지 재결합 없이 머물렀습니다.
- 16:23:25 세션 시작, 16:23:33 화면 시작. 화면이 **106초** 나왔습니다(끊김은 있었음).
- 16:25:14부터 화면 데이터가 멈췄고, 5초 뒤 16:25:19에 `screen stream timeout - body`가 났습니다. 대기 시간이 200ms에서 5초로 바뀐 것이 확인됩니다.
- 16:25:31 iPhone이 연결을 끊었고, 16:25:34 세션이 `-6753`(kConnectionErr)으로 끝났습니다. AirPlay 시각 동기 왕복은 최소/최대/평균 4/736/79ms였습니다.
- 화면이 나오던 동안 수신 속도(5초 평균)는 0.15~11.4Mbit/s, 대개 1.6~5.5Mbit/s였습니다. block ack를 끈 23절의 0.6~3Mbit/s보다 높습니다. TID 0, 2, 4에 block ack 세션(64)이 열렸습니다.
- 동글→iPhone 송신은 여전히 나빴습니다.
  - ping 손실: 화면이 나오던 동안 0~61%, 세션 뒤 86~100%
  - 재전송: 송신 2242건 중 retry 1300, 실패 89
  - 송신 속도: MCS4~6
  - 수신 신호: −34dBm
- 16:24:19~24에는 동글이 5초에 3381·2925패킷을 보냈습니다. 헤드유닛 자신의 TCP 출력은 839·1853이었으므로 약 2500패킷은 헤드유닛이 만든 것이 아닙니다.
  - usbwifi.hotspot은 LTE 공유(MASQUERADE 192.168.43.0/24 → rmnet+, DNS DNAT)를 켭니다. iPhone의 인터넷 트래픽이 이 경로로 동글의 약한 송신 방향을 함께 쓴 것으로 보입니다.
  - 샘플러가 포워딩 카운터를 남기지 않아 확정은 아닙니다.

### 판단
- 소프트웨어 쪽 장애는 해결됐습니다: 재부팅 없음, 훅 동작, 화면 대기 패치 동작.
- 세션을 끝내는 것은 **동글→iPhone 무선 송신**입니다. 트래픽이 없을 때도 손실되고, 6·7차(두 드라이버 모두)와 같은 양상입니다.
- 후보는 세 가지입니다.
  - 동글 하드웨어: 1-stream 프레임을 내보내는 경로 A의 안테나·급전
  - USB 전원: 송신 전류에서 전압 강하
  - 설치 위치
- 경로 A 가설은 소프트웨어로 시험할 수 있습니다. usbwifi.hotspot의 v5.8.7.1 드라이버에도 v5.13.1과 같은 `trxpath` 코드가 있습니다(`phydm_config_trx_path_v2`, `config_phydm_trx_mode_8822b` 동일, 입력 검사 한 줄만 다름).

### apsync 0.1.10 (trylog 8)
- **block ack 기본값을 드라이버에 맡김**(`rx_ampdu=auto`). 8차 재부팅의 원인은 `drv_cfg` 읽기였고, v5.8.7.1에서는 켠 상태로 문제가 없었으며 처리량이 높았습니다. 독립 구성은 드라이버를 차량에서 시험하기 전까지 거부를 유지합니다.
- **송신 경로 시험의 충돌 보호**
  - phydm 명령은 차량에서 처음 쓰는 드라이버 입력입니다. 여기서 커널 패닉이 나면 부팅 때마다 반복되고 HMG-API 부팅 보호에 걸립니다(`drv_cfg` 때처럼).
  - 경로를 바꾸기 전에 부팅 ID를 `<RT_BASE>.txp-guard`에 쓰고 sync합니다. 경로가 1분 동안 유지되면 이 파일을 지웁니다.
  - 다음 부팅에서 이전 부팅의 파일이 남아 있으면, 그 부팅이 경로를 바꾼 지 1분 안에 꺼진 것입니다. 이때 시험을 끕니다: 설정 파일에 `txpath=driver`와 `#txpath-off <날짜>`를 씁니다.
  - trylog 8은 `#txpath-off`가 있으면 스틱의 `EV6KR-TUNE.txt`에서 txpath 줄을 빼고 적용합니다. 다시 켜려면 `EV6KR-TUNE-RESET`을 함께 둡니다(RESET을 먼저 처리).
- trylog 8은 logcat 사본(`logcat-now.txt`, debug logcat)에서도 USB 일련번호 줄을 거릅니다. 7판까지는 커널 로그만 걸러서, logcat에 모뎀·USB 스틱의 일련번호가 남았습니다. Mac의 로컬 사본은 지웠습니다.
- 테스트: apsync 52개, 독립 구성 20개(sh, dash, mksh).

### 다음 실험 (한 번에 하나씩)
1. `txpath=cycle`(+`rx_ampdu=auto`): 카플레이를 연결한 채 약 4분. apsync 로그의 `dongle TX path` 줄에 경로마다 ping 응답 수가 남습니다.
   - 한 경로만 확실히 좋음 → 동글 안테나·급전 문제. 그 경로로 고정(`txpath=b` 등).
   - 모두 나쁨 → 전원(외부 전원 USB 허브), 위치(짧은 연장선으로 동글을 트인 곳에), 다른 동글(RTL8831BU: usbwifi.hotspot이 `8851bu` 드라이버도 올림).
2. 필요하면 USB 핫스팟의 LTE 공유 끄기(iPhone은 자기 모바일 데이터를 씀)

## 25. 열세 번째 시도 (apsync 0.1.10, 2026-11-08 19:34 전후): 핫스팟이 안 뜸, 로그는 비어 있음

- 사용자 관찰: 0.1.10 설치와 `txpath=cycle` 적용 뒤 핫스팟이 만들어지지 않는 것 같음. 새 동글(RTL8831BU)도 같음.
- 스틱의 `EV6KR-TRYLOG/`(19:34)는 파일이 모두 0바이트였습니다. 만들어진 파일은 `summary.txt`, `maps/`, `hmgapi-log*.txt`, `apsync*.log`, 첫 debug logcat 사본까지이고, 그 뒤(`usbwifi-daemon.log` 등)는 없습니다.
  - Android vold는 vfat를 `dirsync`로 올립니다. 파일 생성은 바로 기록되고, 내용은 나중에(스크립트 끝의 `sync` 또는 커널의 지연 쓰기) 기록됩니다.
  - 따라서 스틱은 trylog가 100번째 줄(첫 debug logcat 거르기)에 있을 때 빠졌습니다. trylog 8은 설정 파일을 맨 끝에서 적용하므로, **`txpath=cycle`은 적용되지 않았습니다.**
  - 장치에 남은 설정은 16:2x에 넣은 `rx_ampdu=auto`입니다. 0.1.10의 동작은 0.1.9 + `rx_ampdu=auto`(16:23에 핫스팟·세션이 된 조합)와 같고, phydm 명령은 보내지 않습니다(0.1.9 대비 차이는 crash guard, `tune_set`, 기본값 한 줄뿐).
  - RTL8831BU는 `8851bu` 드라이버라 경로 시험 대상도 아닙니다. 두 동글이 함께 안 되므로 동글이나 0.1.10보다 헤드유닛 쪽 상태(usbwifi.hotspot 데몬, HMG-API 설치 뒤 재부팅 전 상태 등)가 의심됩니다. 로그가 없어 확인하지 못했습니다.
- Mac의 BSD grep으로 11MB debug logcat을 `-v -i -E`로 거르는 데 0.28초. 거르기 자체가 수 분 걸릴 정도는 아닙니다. 사용자가 설정만 넣는 실행으로 알고 일찍 뺀 것으로 봅니다(완료를 알 수단이 없었음).

### trylog 9
- 단계 1에서 설정 파일을 먼저 적용하고 sync합니다(스틱을 일찍 빼도 설정은 들어감). 적용 전 장치의 설정(지난 시도에 쓰인 값)도 남깁니다.
- 단계마다 `[stage N done <시각>]`을 쓰고 sync합니다. 어디까지 저장됐는지 보입니다.
- 시작과 끝에 헤드유닛 토스트(`com.hkmc.intent.action.TOAST`): "EV6KR 로그 수집 중…", "EV6KR 로그 수집 완료: 스틱을 빼도 됩니다".
- 추가 수집: usbwifi.hotspot의 `config/hotspot.conf`(비밀번호·STA 값 가림), pid 파일별 데몬 생존과 대기 지점(`/proc/<pid>/wchan`), 디스크 대기(D 상태) 프로세스와 데몬의 자식 프로세스, USB 장치 목록(vendor:product, 제품명), `vm.dirty_*`, USB 마운트, dmesg의 `hung`/`blocked for`, usbwifi `ui.log`.
- 작은 로그(apsync, usbwifi 데몬·hostapd·dnsmasq, HMG-API, dmesg)를 먼저, 큰 로그(netsample, debug logcat, logcat)를 나중에 받습니다. 독립 구성 로그는 그 모드가 설치돼 있을 때만 받습니다(지난 수집은 남은 11MB를 매번 복사).
- mksh에서 `${x#*(}`는 확장 glob `*(...)`의 시작으로 읽혀 "no closing quote"가 납니다. 괄호는 `\(`로 씁니다.

### 다음
1. 동글(RTL8812BU)을 꽂은 채 헤드유닛을 재시작하고, iPhone의 Wi-Fi 목록에 `Kia_xxxx`가 보이는지 확인합니다.
2. 되든 안 되든 trylog 9로 수집합니다(토스트가 뜰 때까지, 약 1분).
3. 핫스팟이 돌아오면 RTL8831BU로 카플레이를 먼저 시험합니다. 다른 칩이므로 "동글 문제인가"에 가장 직접적인 답이 됩니다. 그다음 RTL8812BU로 `txpath=cycle`을 시험합니다.

## 26. 열네 번째 수집 (2026-11-08 23:32, 23:38): 핫스팟 복구, 경로 B 송신 불량

로컬 사본(일련번호 줄 제거, 비밀번호 가림)은 저장소 밖 `~/hmg-private/trylogs/2026-11-08_2332`, `..._2338`에 있습니다.

### 핫스팟이 안 떴던 19:34~19:41
- usbwifi.hotspot이 LTE로 **GitHub에서 스스로 업데이트**합니다(`AUTO_UPDATE=1`). 오늘만 v2.0.3(16:22), v2.0.4(19:37:39), v2.0.8(23:32:23)이었습니다.
- 19:35:29 usbwifi 서비스 정지 → 19:36:43 재시작(RTL8831BU, CD-ROM 모드 전환) → 19:37:30 AP가 2.4GHz ch6으로 한 번 바뀜 → apsync가 5GHz ch149로 되돌림(재시작 2회) → v2.0.4로 바뀐 데몬이 다시 시작.
- 그 뒤 19:41까지 AP가 20~40초마다 다시 만들어졌습니다. 데몬 로그에는 매번 `SoftAP active`가 찍혔지만, 휴대폰은 붙을 틈이 없었습니다.
- 재부팅 뒤(23:32:44)에는 RTL8812BU로 바로 떴습니다. 19:34 trylog 8은 일찍 빠졌는데도 `txpath=cycle`이 장치에 들어가 있었습니다(25절의 추정은 틀림). 언제 들어갔는지는 모릅니다.
- v2.0.8은 드라이버를 올릴 때 `rtw_country_code=KR`을 덧붙입니다. 다음 부팅부터 적용되는 우리가 바꾸지 않은 변수입니다.

### 송신 경로 시험 (RTL8812BU, 23:32~23:35, 9단계 중 5단계)
| 단계 | 경로 | ping 응답 | 수신 속도(5초) | 일 |
|---|---|---|---|---|
| 23:32:48~ | A | 2/8 | 1.4~2.5Mbit/s | 23:32:49 세션, 23:32:55 화면 |
| 23:33:09~ | B | 3/8 | 2.4 → 1.0 → 0.05 | 23:33:16 `screen stream timeout`(전환 7초 뒤) |
| 23:33:34~ | AB | 10/16 | 0.1 → 3.0 | 23:34:04 세션 끝(74초, -6753) |
| 23:34:00~ | A | **16/16** | 1.6 → **7.25** → 4.6 | 23:34:11 새 세션·화면 |
| 23:34:24~ | B | **0/16** | 4.6 → 0.14 | 23:34:38 세션 끝(26초, -6753) |

- 경로 B로 바꿀 때마다 링크가 무너졌습니다. 시험 자체가 이번 끊김 두 번을 만들었습니다.
- 수신 SNR은 경로 A/B가 비슷합니다(37/34, 37/38, 38/35dB). **체인 B는 받기는 정상이고 내보내기가 불량**입니다.
- 경로 A만으로는 최고 7.25Mbit/s, 응답 16/16이었습니다. "경로 A가 약하다"는 24절 가설은 틀렸습니다. 기본값(A)이 셋 중 가장 좋습니다.
- 드라이버는 1-stream 프레임은 A로만 보냅니다. 2-stream 데이터(MCS8~15)와 1-stream 2TX(STBC/CDD)에는 체인 B도 씁니다. 6·7·12차의 높은 재전송(58~89%)을 이것으로 설명할 수 있습니다.

### 다음 실험
- `txpath=driver`로 되돌림(재연결 때마다 경로 시험이 다시 돌기 때문).
- **1T2R**: v5.8.7.1 모듈 인자 `rtw_rf_path=1`(RF_1T2R: 송신 A, 수신 A+B). `rtw_hal_rfpath_init`이 IC 능력(2T2R)의 부분집합이면 받아들이고, `max_tx_cnt`·`tx_nss`가 1이 됩니다. usbwifi.hotspot은 `config/hotspot.conf`의 `MODULE_ARGS`로 드라이버를 올리고, 드라이버가 인자를 거부하면 기본 인자로 다시 올립니다(v2.0.8에서 확인). 다음 부팅부터 적용됩니다.
- RTL8831BU(1T1R 칩)로 같은 시험. 체인 B 문제를 하드웨어로 피합니다.

### trylog 10
- 이전 수집을 `EV6KR-TRYLOG.1`, `.2`…로 남깁니다(한 번에 여러 시도를 모아도 덮어쓰지 않음).
- `EV6KR-RFPATH.txt`(`1T2R` 또는 `default`): usbwifi `MODULE_ARGS`에서 `rtw_rf_path=`를 빼고 1T2R이면 `rtw_rf_path=1`을 붙입니다. 처음 바꿀 때 원본을 `hotspot.conf.ev6kr-orig`로 남깁니다. `default`는 원래 줄로 돌립니다(Mac 시험: 두 번 적용해도 한 번, 되돌리면 원본과 같음, 비밀번호의 `\`·`$` 보존).
- 요약에 `MODULE_ARGS`·`AUTO_UPDATE`, `/sys/module/88x2bu/parameters/`(rtw_rf_path, rtw_tx_nss, rtw_rx_nss, rtw_country_code), 마지막 드라이버 적재 줄을 남깁니다.
- 23:32 수집은 20초 만에 끝났습니다(단계 1→4).

## 27. 새 동글(RTL8851BU)이 CD-ROM에서 바뀌지 않음 (2026-11-08 23:50)

- 차(19:36, 19:40): 두 번 모두 `0bda:1a2b` "Realtek DISK"로 잡혔습니다. usb-storage가 붙고 SCSI INQUIRY에 `CD-ROM RTK Driver Storage 2.04`로 답했으며, 66초·73초 동안 리셋 없이 유지됐습니다. 이 커널은 `CONFIG_BLK_DEV_SR` 없이 `CONFIG_CHR_DEV_SG=y`라서 `sg0`만 생깁니다.
- 이런 Realtek "ZeroCD" 동글은 가상 CD를 꺼내야(SCSI START STOP UNIT, LoEj=1: usb_modeswitch `-K`/StandardEject, Linux `eject`) 무선랜 id로 다시 잡힙니다.
- usbwifi.hotspot(v2.0.8까지)의 `trigger_usb_modeswitch`는 usb-storage를 떼고 CD 인터페이스를 `rtl8851bu`에 bind합니다. USB 드라이버는 id 표에 없는 장치(`1a2b`)를 받지 않으므로 전환되지 않습니다. 그동안 데몬은 이전 동글이 남긴 `rtwlan0/1`에 AP를 띄우고 `SoftAP active`를 기록했습니다(실제 무선 없음).
- Mac(xHCI): `0bda:1a2b` "DISK"로 잡히고 macOS가 DVD 드라이브(type 5)로 붙였습니다. 하지만 bulk 전송이 응답하지 않아 macOS가 약 30초마다 리셋하다가 포기했습니다. libusb로 보낸 CBW(ALLOW MEDIUM REMOVAL, eject)도 bulk OUT 시간 초과였고(제어 전송·mass storage reset·clear halt는 성공), 포트 리셋 뒤에는 버스에서 사라졌습니다. Mac에서는 전환을 확인하지 못했습니다.
- 판단: USB 제어 경로는 살아 있고, 차(EHCI)에서는 bulk도 됐습니다. 결함 여부는 Windows/Linux PC에서 확인합니다(드라이버 설치 또는 `usb_modeswitch -KW -v 0bda -p 1a2b` 뒤 `lsusb`에 `0bda:b851`/`b831`이 보이는지).
- 차 쪽 해결안(미구현): apsync가 `0bda:1a2b`를 보면 usb-storage를 다시 붙이고, vendor `RTK`/model `Driver Storage`인 `sgN`을 찾아 sg 쓰기 인터페이스로 ALLOW MEDIUM REMOVAL과 START STOP UNIT eject를 보냅니다(36바이트 `sg_header` + 6바이트 CDB를 `dd`로 한 번에 씀). `/dev/sgN`은 ueventd가 만듭니다(확인 필요).

## 28. 1T2R 첫 시도 (2026-11-08 23:49~23:59): 1T2R이 적용되지 않았음

- 00:03 수집의 uptime은 1176초(23:43:40 부팅)였고, 드라이버 인자는 `rtw_rf_path=8`(RF_TYPE_MAX, 칩 기본 2T2R), `rtw_country_code=KR`(usbwifi v2.0.8이 덧붙임)이었습니다. 23:48 스틱이 `MODULE_ARGS`에 `rtw_rf_path=1`을 넣었지만 그 뒤로 재부팅이 없어서, 23:49~23:59 시험은 기존 2T2R로 돌았습니다.
- 23:50 세션: 화면 22초(1.0~1.9Mbit/s) 뒤 `screen stream timeout`, 세션 65초(-6753). 그 뒤 iPhone은 재접속만 반복했습니다. 23:59~00:03에는 새 동글(CD-ROM)이 다시 꽂혔습니다.
- 샘플러의 `rx_signal`에 송신 속도가 남습니다. 2T2R에서는 `MCS15`/`MCS10`/`MCS11`(2-stream, 체인 B 사용)이 자주 보였습니다. 1T2R이면 `MCS7` 이하여야 합니다.
- 이 드라이버 빌드는 커널 로그를 남기지 않습니다(`RTW:` 줄 없음). 실제 송신 체인은 BB 0x80c 하위 바이트로 알 수 있습니다(`(tx_path<<4)|tx_path`: 2T 0x33, A만 0x11). 다음 apsync에서 읽을 후보입니다.
- **trylog 11**: `rtw_rf_path`는 0644 모듈 인자이고, 드라이버는 동글이 꽂힐 때마다(probe의 `loadparam`) 이 값을 읽습니다. 그래서 `EV6KR-RFPATH.txt`가 `/sys/module/88x2bu/parameters/rtw_rf_path`에도 1(또는 `default`면 8)을 씁니다. 스틱 다음에 꽂는 동글부터 재부팅 없이 1T2R입니다. `MODULE_ARGS`는 이후 부팅용으로 그대로 둡니다.

## 29. 1T2R 시험 (2026-11-09 00:08~00:12): 적용됐지만 송신 손실은 남음

- 00:08:17 스틱이 `rtw_rf_path`를 1로 바꿨습니다(실행 중 인자). 00:08:53 기존 동글 AP. 00:10:32 재부팅. 직전 00:10:26~29에 HMG-API 앱 화면과 버튼음이 있고 크래시 흔적(pstore 등)은 없어서 사용자 재시작으로 봅니다. 새 부팅은 `MODULE_ARGS`의 `rtw_rf_path=1`로 드라이버를 올렸습니다.
- **1T2R 적용 확인**: 두 부팅 모두 송신 속도가 MCS4~5뿐이었습니다(2T2R 때의 MCS8~15 없음).
- 첫 부팅(실행 중 전환): 00:09:43 iPhone 접속, 00:09:47·00:09:58 pair-verify 중 연결 리셋(-6753). 세션은 만들어지지 않았습니다.
- 새 부팅: 00:11:35 세션, 00:11:38 화면, 00:12:14 화면 멈춤, 00:12:15 세션 끝(46초). `screen stream timeout` 없이 끝났고 00:12:20에 동글이 빠졌으므로, 끝은 동글을 뺀 것으로 보입니다.
  - 수신 속도(5초): 4.3 → 1.2 → 2.5 → 1.1 → 0.25 → 0.12Mbit/s. 화면은 끝나기 전에 이미 거의 멈춰 있었습니다.
  - ping 손실: 80~93%(00:11:36), 73~80%(00:12:12). 응답 중복이 최대 +8개 있었습니다. iPhone이 동글의 ACK를 못 받아 다시 보낸 흔적입니다.
  - iPhone은 접속 뒤 동글을 뺄 때까지 재접속하지 않았습니다(2T2R 때는 반복). 표본이 짧아 개선이라고 보기는 어렵습니다.
- 판단: 체인 B 송신은 사실상 죽어 있고, 체인 A만 써도 송신 손실이 큽니다. 수신은 두 체인 모두 강합니다(SNR 31~38dB). **동글 송신부(하드웨어) 또는 USB 전원**이 원인으로 남습니다. 소프트웨어 설정(block ack, 경로, 1T2R)으로는 고쳐지지 않았습니다.
- 다음: 다른 동글(RTL8851BU는 PC에서 정상 확인 후 차에서 CD 꺼내기 구현), 외부 전원 USB 허브, (소프트웨어로 싸게) 5GHz 36번 채널. 드라이버에는 `tx_power_offset` proc과 `rtw_target_tx_pwr_5g_a/b` 인자도 있지만 차에서 써 본 적이 없습니다.

## 30. apsync 0.1.11: ZeroCD 동글의 CD 꺼내기 (ipTIME AX900UA, RTL8831BU)

- 새 동글은 ipTIME AX900UA(RTL8831BU, Wi-Fi 6 + 블루투스)입니다. 이 커널에는 `CONFIG_BT_HCIBTUSB`가 없어서, 전환 뒤 블루투스 인터페이스는 아무 드라이버에도 붙지 않습니다(차 블루투스와 무관).
- `shared/rtwlan.sh` `zerocd_check`(tunewatch, 3초마다):
  - `ZEROCD_IDS`(기본 `0bda:1a2b`)인 USB 장치를 찾고, 인터페이스의 `host*/target*/H:C:T:L/scsi_generic/sgN` 가운데 SCSI vendor가 `RTK`인 것을 찾습니다(readlink 없이 경로로).
  - usb-storage가 떨어져 있으면 다시 bind하고 최대 `ZC_WAIT`(3)초 기다립니다(usbwifi.hotspot이 매번 unbind함).
  - `/dev/sgN`에 `dd bs=42 count=1`로 `bin/sg-allow.bin`(1e: ALLOW MEDIUM REMOVAL), `bin/sg-eject.bin`(1b … 02: START STOP UNIT, LoEj)을 씁니다. 파일은 32비트 ARM `struct sg_header` 36바이트(pack_len 42, reply_len 36, 나머지 0) + 6바이트 CDB입니다. sg v2 쓰기 경로는 input_size 0, reply 0이라 데이터 전송 없음(`SG_DXFER_NONE`)으로 명령만 보냅니다. dd는 장치 파일에 truncate하지 않습니다(`may_open`이 문자 장치의 O_TRUNC를 지움).
  - 꽂을 때마다(포트+devnum) 최대 `ZC_MAX`(4)번. 같은 포트에 다른 id가 나타나면 `USB device at 4-1 after the CD: <vid:pid> (<product>)`를 남깁니다.
  - 로그: `dongle CD-ROM … eject sent through sgN`, `no SCSI device`, `no /dev/sgN node`, `still a CD after 4 tries`.
- 드라이버 `/proc` 접근(샘플러, 튜닝, 송신 경로)은 `RTL_PROC_DIR=rtl88x2bu`로 한정했습니다. 8851bu 드라이버의 `/proc` 항목은 차에서 읽어 본 적이 없습니다(`drv_cfg` 교훈).
- 확인할 것: `/dev/sgN`이 ueventd로 생기는지(trylog 12가 스틱 자신의 sg로 확인), 전환 뒤 id(`0bda:b831`이면 usbwifi와 8851bu 드라이버 표에 있음. ipTIME 고유 id면 `new_id` 추가 필요).
- 테스트: apsync 58개(ZeroCD 5개, 8851bu `/proc` 1개 추가), 독립 구성 통과(sh, dash, mksh). 차량 미시험.
- trylog 12: `/dev/sg*` 목록, `/sys/class/scsi_generic/*/device/{vendor,model}`, apsync 로그의 CD 줄.

## 31. 열다섯 번째 수집 (apsync 0.1.11 + ipTIME AX900UA, 2026-11-09 00:35~00:37): 처음으로 깨끗한 세션

- 00:34:56 apsync 0.1.11 시작. 00:35:14 `dongle CD-ROM 0bda:1a2b at 4-1` → `eject sent through sg0 (try 1 of 4)`. 00:35:18 `USB device at 4-1 after the CD: 0bda:b831 (802.11ax WLAN Adapter)`. sg 쓰기 방식의 꺼내기가 첫 시도에 됐고, `/dev/sg0`도 ueventd가 만들었습니다.
- 00:35:31 usbwifi가 8851bu의 `rtwlan2`에 AP를 띄움, 00:35:34 `AP-ENABLED`(CD 꺼내기부터 20초).
- 00:35:48 iPhone 접속 → 00:35:49 pair-verify 1·2가 10ms 안에 끝나고 세션 시작(이전 동글은 수 초 걸리거나 리셋), 00:35:50 화면.
- 00:35:58 화면 재시작 1번(timeout 아님) 뒤 **00:35:59~00:37:02 63초 동안 끊김 없음**. 00:37:05 동글을 뽑아 끝남(세션 76초). 재접속 0번, `screen stream timeout` 0번.
- 수신 속도(5초 평균): 1.2, 0.3, **17.7**, 3.2, 3.3, 8.8, 0.9, 4.5, 9.7, 1.5, 3.6, 1.5Mbit/s. 송신 오류·드롭 0.
- iPhone ping: **0% 손실**(5/5, 56·1400바이트, 두 번). RTL8812BU에서는 같은 거리에서 50~93%였습니다. 다른 Apple 기기(.10)의 손실은 절전 응답 없음으로 봅니다.
- 결론: 끊김의 원인은 **RTL8812BU 동글의 송신 하드웨어**였습니다. 소프트웨어 구성(usbwifi.hotspot + apsync 0.1.11 + 모드 0.1.8)은 정상 동작합니다.
- 정리: 스틱의 `EV6KR-RFPATH.txt`를 `default`로 바꿨습니다(다음 스틱 실행 때 usbwifi `MODULE_ARGS`에서 `rtw_rf_path=1`을 빼고 실행 중 인자도 8로 돌림. 88x2bu에만 해당).
- 다음: 10~15분 이상 실제 주행(지도·음악·통화), 시동을 껐다 켠 뒤 자동 연결(부팅 때 CD 꺼내기 → AP → 카플레이까지 걸리는 시간).

## 32. apsync 0.1.12: 차 LTE 공유 끄기 (순정 동작)

- usbwifi.hotspot의 `ENABLE_LTE_NAT=1`(기본)은 `ip_forward=1`, `192.168.43.0/24 → rmnet+` MASQUERADE, DHCP 게이트웨이(option 3)와 통신사 DNS(option 6)를 줍니다. iPhone은 이 Wi-Fi를 인터넷 연결로 보고 자기 트래픽을 차 모뎀으로 보냅니다. 00:37 부팅은 `Forwarding=1`, `ForwDatagrams=6258`이었습니다.
- 순정 카플레이 핫스팟은 인터넷을 주지 않습니다. iPhone은 Wi-Fi를 카플레이에만 쓰고 데이터는 셀룰러로 보냅니다.
- 0.1.12: `ENABLE_LTE_NAT`를 관리 키에 넣고 항상 0으로 씁니다(30초마다, 대시보드나 OTA가 바꿔도 되돌림). 바뀌면 usbwifi를 재시작합니다. 재시작하면 데몬이 기록해 둔 NAT·DNAT 규칙을 지우고, dnsmasq를 게이트웨이 없이(`--dhcp-option=3`) 다시 띄웁니다. 로그: `car LTE sharing on the USB hotspot off (ENABLE_LTE_NAT 1 -> 0)`.
- 백업: 0.1.11에서 올라온 차는 백업에 이 키가 없습니다. 처음 바꾸기 전 값을 한 번만 덧붙입니다(`saved the USB hotspot's own ENABLE_LTE_NAT for uninstall`). 제거할 때 원래 값(1)으로 돌립니다.
- 설정 파일 `lte_share=1`이면 다시 공유합니다(기본 0).
- usbwifi는 NAT를 꺼도 DNS DNAT(192.168.43.1:53 → 통신사 DNS)를 남깁니다. MASQUERADE가 없어서 밖으로 나가지 못하고, 게이트웨이가 없으니 iPhone도 인터넷 용도로 쓰지 않습니다.
- 테스트: apsync 62개(LTE 4개 추가), 독립 구성 통과(sh, dash, mksh). trylog 13은 `ENABLE_LTE_NAT` 줄도 남깁니다(스틱에 복사함).

## 33. 카플레이 모드 0.1.9: ★ 키에 "Apple CarPlay"

- `mod/mod.json`에 `provides.star_key` 한 항목: `{"id": "carplay", "title": "Apple CarPlay", "broadcast": "com.hkmc.intent.action.DIPO_CUSTOM_SHORTCUT"}`. HMG-API가 ★ 목록 두 화면(`CustomButtonSetting` 헤드유닛·내비 ★, `CustomButtonSettingSWRC` 운전대 ★)에 선택지로 넣고, 저장값은 `hmgapi.star.wireless-carplay-kr.carplay`입니다. ★를 누르면 `StarKey.run`이 이 broadcast를 보냅니다.
- 순서: HMG-API 자신의 "Open HMG-API" 다음에 모드 항목이 모드 폴더 이름 순(`Arrays.sort`)으로 붙습니다. 이 차는 `nemesis-shortcut`("Open NEMESIS") 다음이 `wireless-carplay-kr`이라 세 번째입니다. id가 앞서는 모드를 더 설치하면 밀립니다.
- 국내형 순정 DiPO(`HKMC_DiPO.odex`, md5 caf67d3b…)는 `DipoService`에서 이 액션을 권한 없이 `registerReceiver`하고, `w.onReceive`가 처리합니다.
  - 비상 모드이거나 `isDipoActivated()`가 아니거나 `mCarPlayUtils`가 없으면: 무시
  - 카플레이가 연결돼 있으면: 화면을 켜고 카플레이 화면으로 전환(메시지 0x46)
  - 그 밖의 경우: DiPO의 다른 분기(차량 확인 필요)
- 이 차의 on-car 맵에 ButtonSettings 31개 지점이 모두 있고, ★ 목록에는 이미 모드 항목 2개가 나옵니다.
- 번들 이름에 모드 버전을 넣었습니다: `ev6kr-wireless-carplay-<apsync>-mod<mod>-nemesis.zip`. 같은 apsync에 새 모드를 넣으면 기존 파일을 바꾸지 않고 새 파일이 생깁니다(0.1.12 번들은 그대로).
- 설치 뒤 헤드유닛 재시작 필요(모드는 부팅 때 zygote가 읽음).
- 차량 확인(2026-11-09, 사용자): ★ 키로 카플레이 화면이 열립니다.

## 34. 카플레이 길안내(TBT): T맵은 되고 네이버지도는 안 됨, 모드 0.1.10 진단 로그

- 차량 확인(2026-11-09): 같은 구성(apsync 0.1.12 + 모드 0.1.9)에서 **T맵은 계기판·HUD에 길안내가 나오고, 네이버지도는 나오지 않습니다**. 그래서 모드의 TBT 경로는 동작합니다(iAP2 서버가 RouteGuidance를 iPhone에 알림 → DiPO가 시작 요청 → HMG-API 리스너 → CpTurns → NavigationCluster).
- 00:35~00:37 수집(앱 미확인)에서 확인한 것:
  - iAP2 서버가 식별 정보에 `RouteGuidanceComponent0`를 넣음(블루투스 세션 4, 카플레이 채널 세션 5 모두): `Route... GetComponet mName RouteGuidanceComponent0`
  - DiPO 프로세스에 `Iap2SvcInit(HMGAPI_RG, 0x1000) = true`
  - iPhone이 길안내를 잡자(`turns controller`, 00:36:19) DiPO가 `Iap2SvcStartRouteGuidanceUpdate`를 부르고, 30바이트가 카플레이 채널로 나감
  - 그 뒤 47초 동안 DiPO 프로세스에서 NavigationCluster 호출이 없었고, iPhone에서 들어오는 iAP 메시지 수도 늘지 않음(초당 1~3개, 길안내 전과 같음). 그때 쓴 앱이 길안내 정보를 보내지 않은 것으로 보입니다.
  - `iAP2UsedRouteGuidance[0]` 줄은 `checkSupportsFeatures` 안에서 찍히고, 모드는 그 뒤(after 훅)에 1로 바꿉니다. 이 줄은 문제가 아닙니다.
- iPhone은 RouteGuidanceUpdate에 앱 이름(SourceName, 항목 19)과 "이 앱이 계기판 길안내를 지원하는지"(SourceSupportsRouteGuidance, 항목 20)를 넣습니다. 서드파티 앱은 앱이 CarPlay 길안내 메타데이터를 직접 제공해야 차 계기판에 나옵니다. 네이버지도가 이를 제공하지 않으면 모드에서 고칠 수 있는 부분이 없습니다.
- 모드 0.1.10(진단): CpTurns·Dipo·Wireless에 로그만 추가했습니다(동작 변경 없음).
  - `iAP2: route guidance offered to the phone (stepofspec 110)`: iAP2 서버 프로세스당 한 번
  - `CarPlay: route guidance update #N: …`, `maneuver #N: …`, `lane guidance #N: …`: 처음 5/8/3개, 그 뒤 100개마다. 항목별 `id=iAP2형:값`이고, 도로·장소 이름은 글자 수만, 앱 이름과 거리 문자열(항목 8, 11, 19 / 기동 항목 6)은 그대로 남깁니다.
  - `CarPlay: turn-by-turn …`: `turn()`의 결과를 세션마다 종류별로 한 번씩 남깁니다. 경로 없음(state 0, 앱 이름, 지원 여부), 기동 정보 없음, 현재 기동 목록 없음, 기동 N을 아직 못 받음, 계기판 아이콘이 없는 기동 종류, `to the cluster: icon …`.
  - `CarPlay: DiPO stops the phone's route guidance`, `CarPlay: route guidance session ended: N updates, …`
- 다음 시험: 0.1.10 설치 → 재시작 → T맵과 네이버지도로 각각 1~2분 길안내 → TRY_LOG 수집. 네이버지도에서 `route guidance update`가 아예 없거나 `supports route guidance false`이면 앱 쪽 문제입니다. 기동은 오는데 `no cluster icon`이나 `not received`이면 CpTurns를 고칠 수 있습니다.

## 35. 열여섯 번째 수집 (2026-11-09 00:54, 08:11, 08:17): 24분 주행, 길안내 진단, 모드 0.1.11

- 복사본: `~/hmg-private/trylogs/2026-11-09_005445`, `_081134`, `_081731`, `_081746` (시리얼 줄 제거, 비밀번호 가림).
- **24분 주행 (08:11 수집, apsync 0.1.12 + 모드 0.1.9, 부팅 07:46:18):**
  - 07:46:32 CD 꺼내기(sg0, 첫 시도) → 07:46:35 `0bda:b831`
  - 07:47:07 카플레이 세션 시작(부팅 49초 뒤)
  - 08:11:24 종료(`cpClient=false`, 수집하려고 뺀 것). 그 사이 세션이 끊긴 기록 없음
  - 이 부팅은 debug logcat·netsample이 돌지 않아 핑·처리량 기록은 없습니다.
  - ★ 키: 07:47:10, 07:50:03에 `star key: carplay`(HMG-API가 broadcast 보냄). DiPO가 화면을 바꿨는지는 logcat이 없어 로그로는 확인 못 했습니다.
- **길안내 진단 (08:17 수집, 모드 0.1.10, 부팅 08:13:42):**
  - `iAP2: route guidance offered to the phone (stepofspec 110)`, `Iap2SvcInit(HMGAPI_RG, 0x1000) = true`
  - 08:14:45~08:15:24 **T맵**: `turns controller` → DiPO `Iap2SvcStartRouteGuidanceUpdate` → 0.02초 안에 RouteGuidanceUpdate(구성요소 5, `19='TMAP'`, `20=[1]` 지원함)와 기동 6개(종류 3, 50) → `to the cluster: icon 65 for maneuver type 3`. 차선 정보는 보내지 않음.
  - 08:15:56~08:17:16 **두 번째 앱(네이버지도로 보임)**: DiPO가 같은 시작 요청을 보냈지만 기동 0개, 앱 이름 변경 로그도 없음. iPhone에서 들어온 iAP 메시지는 초당 2.0개로 길안내가 없을 때(2.1개)와 같고, T맵 때는 3.7개였습니다. **네이버지도는 CarPlay 길안내 정보를 보내지 않습니다.** 차 쪽에서 고칠 수 없습니다.
  - 세션 합계: 업데이트 92, 기동 6, 차선 0.
- **T맵 데이터에서 찾은 빈칸:** T맵 기동에는 진출 각도(항목 10, 11)가 없고, 교차로 종류와 주행 방향이 0입니다. CpTurns(원본 그대로)는 급회전·약간회전(47~50)을 정확한 각도가 있을 때만 아이콘으로 바꿨습니다. 그래서 T맵이 "약간 오른쪽"(50)을 보내면 계기판이 비었습니다. keep left/right(13/14), 출구(8), 도로 끝 좌·우회전(20/21), 가능할 때 유턴(26), 경로 끝 도착(10/27)은 아예 매핑이 없었습니다.
- **모드 0.1.11:** `CpTurns.icon`과 `aheadIcon`을 보강했습니다. 번호는 이 모드에서 이미 쓰는 것만 씁니다(AaTurns: 약간 66/71, 급 68/69, 분기 173/174, 출구 86, 회전 67/70, 유턴 72/73, 도착 112/3).
  - 각도 없음(0): 47→69, 48→68, 49→71, 50→66
  - 13→174, 14→173, 8→86, 20→70, 21→67, 26→72/73, 10·27→112(도착하면 3)
  - 각도가 있으면 기존 매핑 그대로. 컴파일된 클래스로 확인했습니다(T맵 형태 21종, 각도 있는 경우 5개).
  - 회전교차로(6, 28~35)와 고속도로 변경(51)은 그대로 비어 있습니다. 쓰이면 0.1.10의 `has no cluster icon` 로그에 남습니다.
  - 차량 확인(2026-11-09, 사용자): 0.1.11 이상에서 T맵 길안내가 계기판·HUD에 정상으로 나옵니다.

## 36. 네이버지도: 앱 설정의 HUD 스위치

- 차량 확인: T맵은 계기판과 HUD 모두 정상입니다.
- 커뮤니티 후기(2024-07 업데이트 이후): 네이버지도는 카플레이 HUD 길안내를 지원하지만, **네이버지도 카플레이 설정(톱니바퀴 → 네비게이션 탭)의 HUD 스위치를 켜야** 보냅니다. 공식 문서는 찾지 못했습니다.
- 35절의 두 번째 구간과 맞습니다. 네이버지도는 "지원 안 함"이나 "경로 없음" 같은 RouteGuidanceUpdate도 보내지 않았고, 앱 이름도 오지 않았습니다. iPhone은 길안내를 시작했지만 앱이 메타데이터를 넘기지 않은 상태입니다.
- 다음: 스위치를 켜고 다시 시험합니다. 모드 0.1.10 이상의 진단 로그에 네이버지도 이름(SourceName)과 기동이 나오는지 봅니다. 켜도 아무것도 오지 않으면, 앱이 차의 식별 정보(RouteGuidanceDisplayComponent의 길이 제한·기동 저장 수, 차선 지원 여부 등)를 보고 거르는지 살펴볼 차례입니다.
- 사용자 확인(2026-11-09): 네이버지도의 HUD 스위치가 꺼져 있었고, 켰습니다.
- 차량 확인(2026-11-09, 사용자): 스위치를 켠 뒤 네이버지도 길안내도 계기판·HUD에 나옵니다. 모드 쪽 변경은 필요 없었습니다.

## 37. 시동 후 카플레이 연결 시간, 모드 0.1.12: DiPO를 블루투스 준비 시점에 시작

- 사용자 관찰(2026-11-09): 연결은 매끄럽지만 실제 카플레이로 넘어가기까지 약 10초가 걸립니다.
- **부팅 08:13:42의 시간표**(35절 08:17 수집, 부팅 뒤 초. debug logcat과 HMG-API 로그):

  | 초 | 일 |
  |---|---|
  | 14 | 동글 인터페이스 `rtwlan0/1` 생성 |
  | 21 / 24 | hostapd `AP-ENABLED` / DHCP 준비(`SoftAP active`) |
  | 19 | Broadcom BT 관리자(BTCM) 시작 |
  | 30 | `BTCM_INIT_COMPLETED` |
  | 34 | BTCM 자동 연결 시작 |
  | 37 | iPhone SPP 연결 |
  | 39 | iPhone이 동글 AP에 자동 접속, DHCP |
  | 41 / 43 | HFP 연결 / 블루투스 연결 완료 |
  | **47** | DiPO가 `BOOT_COMPLETED`를 받아 `DipoService` 시작(DiPO 프로세스는 10초부터 떠 있음) |
  | 48 | 카플레이 라이브러리 로드, 브리지가 SPP 확인, iAP2(블루투스) 시작 |
  | 50 | MFi 인증 성공(1.5초), Wi-Fi 정보 전송 |
  | 51 | `TccCarPlay_Start`, Bonjour로 iPhone 발견(0.2초), pair-verify |
  | 51.5 / 52 | 세션 생성 / 화면 스트림 시작, `DipoActivity` |

- **낭비 구간은 하나입니다.** SPP는 37초에 붙고 iPhone도 39초에 AP에 붙었는데, DiPO 서비스가 47초에야 떠서 11초를 기다렸습니다. 서비스가 뜬 뒤 화면까지는 4~5초이고, 그 대부분은 iAP2 인증(MFi 칩)이라 줄일 여지가 거의 없습니다.
- 다른 부팅도 같은 꼴입니다(같은 스크립트로 계산):

  | 부팅 | BTCM 준비 | SPP 연결 | 폰 AP 접속 | DiPO 시작 | 세션 |
  |---|---|---|---|---|---|
  | 11-09 00:38 | 40 | 44 | 30 | 46 | 53 |
  | 11-09 00:50 | 40 | 46 | 26 | 46 | 52 |
  | 11-09 08:13 | 30 | 38 | 40 | 48 | 52 |

  BT 스택 준비는 부팅마다 30~40초로 흔들립니다. DiPO 시작은 늘 46~48초입니다.
- **원인:** DiPO(`DipoReceiver`, 매니페스트 수신기)는 `BOOT_COMPLETED`에서 `DipoService`를 시작합니다. 매니페스트 수신기 방송은 한 줄로 차례대로 배달되는데, 이 차에서 `BOOT_COMPLETED`는 19초쯤 나가 47초쯤 DiPO 차례가 옵니다. DiPO 수신기는 `com.broadcom.bt.hfdevice.hfbtcm.action.BTCM_INIT_COMPLETED`도 받습니다. 서비스가 아직 없으면 그때도 `startService`를 부르게(`DipoService is not running. skip intent` 분기) 짜여 있습니다. 하지만 이 방송도 같은 줄 뒤에 서므로 실제로는 늘 `BOOT_COMPLETED`가 먼저 닿습니다. 동적으로 등록한 수신기(GPM, 내비)는 바로 받습니다.
  - 같은 방송의 도착 시각(GPM → DiPO): 00:38:45.9 → 00:39:02.7, 00:50:55.5 → 00:51:12.7, 08:14:12.6 → 08:14:42.0. DiPO는 17~30초 늦게 받습니다.
- `DipoService.onStartCommand`는 action 없는 인텐트면 로그만 남기고 `START_STICKY`를 돌려줍니다. 서비스를 미리 시작해 두면 나중의 순정 시작은 아무것도 바꾸지 않습니다.
- **모드 0.1.12:** DiPO 앱 부분이 `BTCM_INIT_COMPLETED`용 수신기를 등록합니다(DiPO 프로세스는 10초에 뜨므로 놓치지 않음). 받으면 부팅 3분 안이고 `DipoService`가 아직 없을 때 DiPO 수신기와 같은 인텐트로 서비스를 시작합니다. 한 번 받으면 해제합니다.
  - 설정 `early_start`(기본 켬, 적용은 재시작)로 끌 수 있습니다.
  - 로그: `bridge: Bluetooth ready N s after power-on, DiPO's service started now, not at boot completed` 또는 `... already running`.
  - 예상: 세션이 SPP 연결 뒤 4~5초에 생깁니다. 08:13 부팅이라면 52초 → 42초쯤이고, BT가 늦은 부팅(00:38, 00:50)은 2~5초 당겨집니다.
  - 차량 확인(2026-11-09, 사용자): 빠른 시작이 동작합니다. 로그로 잰 연결 시간은 아직 없습니다.
- **더 줄이려면(시험 안 함):** iPhone은 BT보다 먼저(26~40초) AP에 붙는 일이 많습니다. iAP2(블루투스) 없이 Bonjour만으로 세션을 시작하면 BT를 기다리지 않아도 됩니다. 하지만 DiPO의 흐름(`onTransportIdentifier` → `createDipo` → `startDipo`)이 iAP2 식별에 묶여 있어 손이 많이 가고 위험합니다. BT 자동 연결 시점(BTCM 준비 뒤 3~4초)은 Broadcom 스택 몫이라 건드리지 않습니다.

## 38. 순정 Wi-Fi 칩 유무 다시 확인 (2026-11-09): 켜지 않아서가 아니라 모듈이 없음

- 계기: Korea Projection(StopDragon/korea-projection, AGPL-3.0)은 "국내형 펌웨어에는 일반 Wi-Fi를 켜는 메뉴가 없어서, Wi-Fi를 한 번도 켜지 않은 차는 칩이 SDIO에 나타나지 않는다"고 보고 `svc wifi enable`로 한 번 켜서 칩을 깨웁니다(그랜저 #7 등). 이 말대로라면 우리 근거였던 "`/sys/bus/sdio/devices` 비어 있음"만으로는 칩이 없다고 단정할 수 없습니다.
- 그 설명 자체는 Broadcom SDIO 모듈에서 맞습니다. 모듈 전원(WL_REG_ON)은 `bcmdhd.ko`를 올릴 때 켜지므로, 드라이버를 올린 적이 없으면 칩이 있어도 SDIO 장치가 없습니다.
- 하지만 이 차에는 SDIO와 무관한 하드웨어 근거가 있습니다.
  - 순정 `libhardware_legacy.so`의 `wifi_get_module_version()`은 `bsp_version_get_bt_version()`을 부릅니다. 이 함수는 `/dev/daudio_info`에 ioctl `0x6964`를 보내 보드의 BT/Wi-Fi 모듈 버전을 받습니다(값 + 1). 드라이버 로드와 상관없이 부팅 때 바로 정해집니다. 버전 5면 `bcmdhd5.cal`, 그 밖이면 `bcmdhd.cal`을 씁니다.
  - 순정 `WifiService.checkAndStartWifi()`는 `com.hkmc.software.wifi.module` 기능이 있어도 **모듈 버전이 3이면 `mWifiHWSupported=false`**로 바꿉니다. 제조사 코드가 버전 3을 "Wi-Fi 하드웨어 없음"으로 처리한다는 뜻입니다.
  - 이 차의 수집 9건(11-08 23:32 ~ 11-09 08:17) 모두 부팅 때 `I/WifiService: [Feature] Hardware(not supported), HW Variant(3), Client(not supported), Hotspot(not supported), Wireless(supported)`를 남겼습니다.
  - Korea Projection의 코드 주석도 같은 신호를 "부품 없음"으로 봅니다(#50: insmod 8초, 버전 3).
  - 부팅 커널 로그에서 SDIO 컨트롤러 `mmc1`(`16460000.sdhc`)이 0.46~0.71초에 카드 초기화를 네 번 시도하고(`Switching to 3.3V signalling voltage failed`), SDIO 카드 발견 줄은 없습니다(보조 근거).
- 판단: 국내형 차 중 모듈이 실제로 있는 차(그랜저, 쏘나타, 니로 등)에는 Korea Projection의 설명이 맞습니다. **이 EV6는 보드 자체가 모듈 버전 3(모듈 없음)을 알려 주므로, Wi-Fi를 켜도 `wlan0`은 생기지 않을 것으로 봅니다.** USB 동글 방식이 맞습니다.
- 확인하려면(하지 않음): `svc wifi enable`이나 `insmod /system/wifi/bcmdhd.ko`를 한 번 해 보고 SDIO 카드와 `wlan0`이 생기는지 봅니다. Korea Projection에 따르면 Wi-Fi를 켜면 USB와 블루투스가 다시 시작되므로, 동글 핫스팟이 잠시 끊길 수 있습니다.
- Korea Projection의 EV6 이슈(#63, 시험 중)는 Wi-Fi 단계까지 가지 못했습니다. 우리 첫 차량 시험(11절)과 같은 `btsettings.projection_helper` 매핑 문제로 무선 모드 훅이 통째로 꺼졌고, 1.7.2에서 그 지점을 빼는 중이라고 합니다.

## 39. 무선 카플레이 곡 정보, 모드 0.1.13 (2026-11-09)

- 사용자: 카플레이로 음악을 들을 때 다음·이전 곡으로 넘겨도 곡 정보가 표시되지 않음.
- 원인(순정 DiPO): `setStartiAP2Service`(난독화 `e/b.e(int)`)는 전송 방식이 Wireless가 **아닐 때만** `Iap2SvcNowPlayingStart()`(곡 정보)와 `Iap2SvcTelephonyStartCallState/Updates()`를 부릅니다. `CarPlayTransportType`은 Wired 0, Wireless 1입니다.
- 차 로그: 무선 세션은 모두 `setStartiAP2Service transportType[1]`이고, NowPlaying을 시작하는 `setStartiAP2Service mIAP2Service [USB]` 줄은 수집 로그 전체에서 0번입니다. 그 뒤 `DipoService`는 `onMediaReceiveTitle() SourceType : HEAD_UNIT`, `onMediaReceiveArtist() is null 아티스트 정보 없음`으로 빈 곡 정보만 받습니다. 그래서 계기판, 미디어 위젯, 분할 화면에 제목·아티스트·앨범 아트가 나오지 않습니다.
- 고친 방법: Korea Projection의 HMG-API 포크(`StopDragon/HMG-API` `korea-build`, 커밋 `577434c`, AGPL-3.0, 니로 하이브리드 260902에서 확인)를 그대로 옮겼습니다.
  - 브리지가 CarPlay 채널 세션(comp=5)의 식별 완료 알림(`noti 0`)을 DiPO에서 감출 때, 0.5초 뒤 `Iap2SvcNowPlayingStart()`를 직접 부릅니다. 세션마다 한 번, 거절되면 0.5초 간격으로 3번까지 시도하고, 세션이 바뀐 뒤의 늦은 시도는 버립니다.
  - iAP2 서버는 현재 세션(길안내와 같은 세션)에 요청을 보내고, 받은 NowPlaying 업데이트를 DiPO를 포함한 모든 리스너에 전달합니다. DiPO는 USB 때와 같은 경로(`onMediaReceiveTitle` 등)로 계기판·위젯에 보냅니다.
  - 이 차의 순서도 맞습니다: `setStartiAP2Service transportType[1]`(00:51:08.04) → `iAP2 connected comp=5`(00:51:11.14) → `dropping iAP2 noti 0`(00:51:12.03).
  - 전화 상태 업데이트는 그대로 둡니다. 새 훅 지점은 없습니다(기존 `dipo.iap2_listener.notify`).
- 설정 `now_playing`(기본 켬, 재시작 후 적용). 로그: `NowPlaying started for the CarPlay-channel session (try N)` 또는 `NowPlaying not started (…)`.
- 시험: `tests/nowplaying-test.sh`(그쪽 호스트 시험 그대로, 23개 통과).
- 차량 확인(2026-11-09, 사용자): 무선 카플레이에서 곡 정보가 표시됩니다(다음·이전 곡 포함). v0.1.13 시험판으로 공개했습니다.

## 40. 동글 추가 확인: ipTIME AX900MINI (2026-11-10)

- 차량 확인(2026-11-10, 사용자): ipTIME AX900MINI도 같은 구성(usbwifi.hotspot + apsync 0.1.12 + 모드 0.1.13)에서 무선 카플레이가 정상 동작합니다.
- 칩셋과 USB id는 아직 로그로 확인하지 않았습니다. 판매 페이지와 검색으로도 칩셋을 찾지 못했습니다. usbwifi.hotspot이 올리는 드라이버(88x2bu, 8851bu) 중 하나가 잡은 것으로 보입니다.
- 확인 방법: 이 동글을 꽂은 상태의 trylog에서 apsync 로그의 `USB device at … after the CD: 0bda:xxxx`(CD-ROM으로 잡히는 경우)나 USB 장치 목록의 vendor:product를 봅니다.
- (11-15 추가) 49절에서 확인했습니다: `0bda:b831`(RTL8831BU, `8851bu` 드라이버)이며 CD-ROM 단계가 없습니다.

## 41. 로그 용량과 정리, apsync 0.1.13 (2026-11-10)

- 점검(배포판 v0.1.13 = apsync 0.1.12 + 모드 0.1.13, 디버그 기본 켬). 지난 trylog의 파일 크기 기준입니다.

  | 파일 (`/data/...`) | 정리 방식 | 크기 |
  |---|---|---|
  | `nemesis/ev6kr.usbap.sync.logcat.txt` (디버그) | 1MB마다 순환 | 1MB × 11개 ≈ 11MB |
  | `nemesis/ev6kr.usbap.sync.netsample.txt` (디버그) | 30분마다 교체, 이전 1개 | 30분에 약 0.55MB, 최대 약 1.1MB |
  | `nemesis/ev6kr.usbap.sync.log` | 서비스 시작(부팅)마다 `.old`로, 이전 1개 | 부팅당 1KB 안팎 |
  | `hmgapi/logs/hmgapi/log.log` (HMG-API, 모드 로그 포함) | 256KB 넘으면 `.1` | 최대 약 0.5MB |

- 발견한 문제
  - 디버그 logcat에 `-r 1024 -n 4`를 줬는데 차에서는 순환 파일이 `.10`까지 남았습니다. 08:11과 08:17 수집을 비교하면 `.1`~`.6`이 `.5`~`.10`으로 그대로 밀려 있어, 실제로 10개까지 순환합니다. Android 4.4 logcat의 `-r`은 값을 붙여 쓸 때(`-r1024`)만 받고, 떨어진 `1024`에서 옵션 해석이 끝나 `-n`이 적용되지 않은 것으로 보입니다(차의 logcat 실행 파일로 확정하지는 않음).
  - `/data` 남은 공간을 보는 코드가 없고, 점검·수집 USB도 `df`를 남기지 않았습니다.
  - 디버그를 끄거나 패키지를 제거해도 디버그 파일(약 12MB)이 남았습니다.
- apsync 0.1.13 (`shared/rtwlan.sh`, `apsync/svc/apsync.sh`, `apsync/scripts/preun.sh`)
  - logcat 인자를 `-r1024 -n 4`로 붙여 씁니다. 그와 별도로 서비스가 30초마다 `.5` 이상을 지웁니다(`debug_trim`). 디버그 logcat은 최대 약 5MB입니다.
  - `/data` 남은 공간이 100MB 아래면 디버그 logcat과 샘플러를 멈추고 그 파일을 지웁니다(`disk_check`, 플래그 `ev6kr.usbap.sync.lowdisk`, 부팅 뒤에도 유지). 공간이 돌아오면 다시 켭니다. 남은 공간은 toolbox `df`(`/system/bin/df`)로 읽고, 읽지 못하면 아무것도 바꾸지 않습니다.
  - 동기화 로그도 256KB를 넘으면 `.old`로 넘깁니다(`log_cap`, toolbox `ls -l`의 크기. 다른 형식이면 아무것도 안 함).
  - 디버그가 꺼진 상태로 서비스가 시작되면(부팅) 남아 있던 디버그 파일을 지웁니다. 수집 USB로 끈 경우 같은 실행에서 먼저 수집하므로 잃지 않습니다.
  - 제거할 때 디버그 파일을 지웁니다(업데이트일 때는 그대로). 동기화 로그는 몇 KB라 남깁니다.
  - 시작 줄에 남은 공간: `apsync start (pid N), /data free: N MB`.
  - 디버그는 여전히 기본으로 켜져 있습니다(시험판).
- 수집 USB(trylog 14): 요약에 `--- disk`(toolbox `df /data /cache /system`, 패키지 로그 파일의 `ls -l`). 점검 USB(preflight 2): `/data` 남은 공간, 100MB 아래면 WARN.
- 시험: `tests/apsync-test.sh` 통과(sh, dash, mksh). 새 항목은 순환 파일 4개 제한, df 크기 해석, 공간 부족 시 정지와 파일 삭제, 회복, 로그 256KB 제한, 디버그 끔 상태의 시작 정리, 업데이트·제거 시 디버그 파일 처리입니다. `tests/hotspot-test.sh`도 통과.
- 차에서 확인할 것: 수집 USB 요약의 `--- disk`에서 `logcat.txt`가 `.4`까지만 있는지, `/data` 남은 공간, `apsync.log` 시작 줄. 연결·길안내·곡 정보가 0.1.12 때와 같은지.
- 다음: 이상이 없으면 0.2로 올려 정식 릴리스로 내고, 디버그는 기본 끔으로 바꿉니다.


## 42. 0.1.13 차량 확인과 0.2.0 정식 릴리스 (2026-11-10)

- 수집: 2026-11-10 20:29, trylog 14. 부팅 44초 뒤 동글 대신 스틱을 꽂아 수집했고, 그 전 부팅(18:09~18:51) 주행이 대상입니다.
  - 구성: usbwifi.hotspot + apsync 0.1.13 + 모드 0.1.13, NEMESIS 1.16.7, HMG-API 1.0.2.
- 디스크와 로그 파일
  - 디스크(`--- disk`): `/data` 991.9M 중 709.7M가 남았습니다(`/cache` 152.2M, `/system` 317.5M 남음).
    - `/data`가 약 1GB로, 처음 가정한 수 GB보다 작습니다.
    - 그래도 진단 로그 상한(약 5MB)은 남은 공간의 1%가 안 되고, 정지 기준 100MB와도 거리가 멉니다.
  - 디버그 logcat: 현재 파일과 `.1`~`.4`만 남았습니다(합계 약 4.5MB). 0.1.12 때는 `.10`까지 약 11MB였습니다. 실행 인자는 `-r1024 -n4`입니다.
  - netsample은 현재 파일과 `.1`, 동기화 로그는 523바이트입니다.
  - 시작 줄은 `apsync start (pid 227), /data free: 709 MB`이고, 공간 부족 기록은 없습니다.
- 카플레이(18:09 부팅)
  - 블루투스 준비 38.1초(early_start), 18:09:57 무선 세션 시작, 18:10:07 곡 정보 시작(try 1).
  - 18:49:04 `AirPlay session ended: Dur=2346 seconds Reason=0/0x0`로 끝났습니다(39분, 정상 종료). 직전 18:48에 후방 카메라와 화면 모드 변경이 있어, 주차한 뒤 끝난 것으로 봅니다.
  - 남아 있는 logcat 범위(18:40~18:51)에 디코더 실패, 화면 타임아웃, 앱 강제 종료가 없습니다.
  - 18:07 부팅은 설치 과정입니다. 18:08:33 동글을 빼서 세션이 2초 만에 끝났고, 18:08:36 설치 USB를 꽂았습니다.
- 작은 문제
  - 수집 USB가 HMG-API 서비스 상태 파일이 없을 때 `cat` 오류를 남겼습니다. trylog 15부터 "none running"으로 적습니다.
  - 수집 USB의 ps·netstat·grep이 파이프가 닫혀 SIGPIPE로 끝난 줄(F/libc)이 logcat에 남습니다. 해가 없어 그대로 둡니다.
  - 진단 logcat이 약 5MB로 줄어, 긴 주행에서는 마지막 10분 정도만 남습니다(이번에는 39분 중 18:40 이후). 연결 과정은 HMG-API 로그의 `bridge:` 줄에 남습니다.
- 0.2.0 (apsync 0.2.0, 모드 0.2.0, usb-hotspot-kr 0.1.3)
  - 진단 로그(logcat 파일, netsample)를 기본으로 끕니다. `<base>.debug`가 있을 때만 켭니다(`debug_on`).
    - 0.1.x의 끄기 스위치 `<base>.nodebug`는 읽지 않고, 서비스가 시작할 때 지웁니다(`debug_start_cleanup`).
    - 꺼진 상태로 시작하면 남아 있던 진단 파일을 지우고 `debug logging off (...)`를 남깁니다. 0.1.13에서 업데이트하면 다음 시작 때 0.1.13의 진단 파일(약 5MB)이 지워집니다.
    - 제거할 때 `.debug`도 지웁니다.
  - 수집 USB(trylog 15)
    - `EV6KR-DEBUG-ON`은 `.debug`를 만들고 `.nodebug`를 지웁니다. `EV6KR-DEBUG-OFF`는 그 반대입니다. 그래서 0.1.x와 0.2.0 모두 스틱을 따릅니다.
    - 요약의 상태 줄은 `debug logging: on/off`입니다.
  - 모드는 코드 변경 없이 버전만 0.2.0으로 올렸습니다. 독립 구성 `usb-hotspot-kr`도 같은 공용 코드를 써서 0.1.3으로 올렸습니다(릴리스에는 넣지 않음).
  - 시험: `tests/apsync-test.sh`, `tests/hotspot-test.sh` 모두 통과(sh, dash, mksh). 새 항목은 기본 꺼짐, 플래그로 켜고 끄기, 0.1.x `.nodebug` 정리, 제거 시 `.debug` 삭제입니다.
  - 진단을 끈 기본 상태는 차량 밖 시험으로만 확인했습니다. 켠 상태의 동작은 이번 0.1.13 수집으로 확인했습니다.

## 43. 계기판 곡 정보, 통화·음성 버튼, 음악 자동 재생 (2026-11-10, 모드 0.2.1)

순정 코드(HKMC_DiPO 260902, automotive-service)와 지금까지의 차량 로그로 찾은 원인과 바꾼 점입니다. 모두 설정으로 끌 수 있고, 재시작 뒤 적용됩니다.

- **계기판 곡 팝업이 제목만 보임 (`cluster_artist`)**
  - system_server의 `ClusterService.updateClusterWithArtistInfo(mode, …, 제목, 아티스트, …)`가 제목과 아티스트를 HUD 패킷(`TP_TxHandleCon_H_UHUD_202`)으로 보내고, 계기판에는 `updateFilenameDelayed(mode, 제목)`로 제목만 보냅니다(11-09 로그의 `updateClusterWithArtistInfo::mode = DIPO`, `updateFileNameWithArtist`, `updateFilename`).
  - 카플레이(DIPO, 0x73)일 때 계기판으로 가는 제목만 "아티스트 - 제목"으로 바꿉니다(최대 63자, `ClusterText`). HUD는 그대로입니다. automotive-service가 올라올 때 훅을 겁니다(HMG-API 버튼 기능과 같은 지점 `framework.hkmc_loader.automotive_service`).
- **통화 중 핸들 통화 버튼이 보류가 됨 (`call_state`)**
  - DiPO의 통화 버튼 처리(`DipoService` 정적 `a(svc, action, flags)`)는 버튼을 뗄 때 통화 목록의 상태로 명령을 고릅니다(통화 상태 1=통화 중, 2=보류, 3=벨·발신, 0=없음).

    | 상태 | 짧게 | 길게 |
    |---|---|---|
    | 없음 | HookSwitch | HookSwitch |
    | 수신 벨 | HookSwitch(받기) | Drop(거절) |
    | 발신 중 | Drop(취소) | Drop |
    | 통화 중 | Drop(끊기) | Drop |
    | 보류 | HookSwitch | HookSwitch |
  - 그런데 무선에서는 `setStartiAP2Service`가 NowPlaying과 함께 `Iap2SvcTelephonyStartCallState`, `Iap2SvcTelephonyStartUpdates`도 건너뜁니다(USB 전용). 통화 목록이 비어 "없음" 줄의 HookSwitch가 나가고, iPhone은 통화 중 HookSwitch를 보류로 처리합니다. 지금까지의 로그에 `onReceiveCallStatus`가 한 번도 없습니다.
  - NowPlaying처럼 무선 세션의 식별 직후 모드가 통화 상태와 통화 업데이트를 시작합니다(`Bridge.CALL_STATE`).
- **통화 없을 때 통화 버튼으로 카플레이 전화 (`call_key_phone`)**
  - 통화가 없으면 순정은 카플레이 화면일 때 HookSwitch, 아니면 "통화 중 아님" 알림입니다.
  - 통화 상태 업데이트가 돌고 있고, 통화가 없을 때(카플레이 통화·TMU 통화 아님, 통화 목록 비어 있음) 짧게 누르면 `DipoActivity`를 `CarPlayMode=2`로 엽니다. DiPO 자신의 전화 표시(`updateDisplay` 2: 화면을 가져온 뒤 `requestUI("mobilephone:")`)와 같습니다. 통화 중과 길게 누름은 순정 그대로입니다.
- **음성 버튼: 카플레이 연결 중 짧게 눌러도 시리 (`siri_key`)**
  - system_server의 `ModeKeyDispatcher.determineWhichAppToSendPttKey`는 카플레이가 연결되어 있고 시리와 순정 음성인식이 둘 다 꺼져 있으면 `SEND_PTT_TO_VR_CARPLAYSIRI`(2, 둘 다)를 고릅니다. 그래서 짧게 누르면 순정 음성인식이 켜지고, DiPO는 시리를 준비(`Prewarm`)만 합니다. 길게 누르면 시리입니다.
  - 이 값을 `SEND_PTT_TO_CARPLAYSIRI_ONLY`(0)로 바꾸고, DiPO의 음성 키 처리(`DipoService.l(action, flags)`)에서 누를 때 시리 `ButtonDown`, 뗄 때 `ButtonUp`을 보냅니다. 짧게 누르면 시리가 열리고, 길게 누르면 누르는 동안 말하기입니다. 카플레이가 연결되지 않았거나 순정 음성인식이 이미 켜져 있으면 그대로입니다.
- **카플레이 연결 때 음악이 자동으로 재생되지 않음 (`audio_resume`)**
  - 11-10 18:48:11 시동을 끌 때 DiPO가 ACC OFF 대기 모드(`onPowerStatusChanged() AccStatus.DELAYMODE`)에서 소리 출력을 빌려오고(`borrowID ACC_OFF_DELAYD_MODE`), 그 소유자 변경을 "마지막 소리는 카플레이가 아님"으로 저장했습니다(`setCpAudioLastMode value = false`, `DipoService.C(false)`).
  - 그다음 연결은 `updateInitAppState() Audio TAKE: UserInitiated`라서 사용자가 재생을 눌러야만 iPhone이 소리를 가져갑니다(20:29 부팅에서 확인). 마지막 소리가 카플레이로 남아 있던 08:14 연결은 `NiceToHave`로 바로 이어받았습니다.
  - 차가 ACC OFF 상태일 때(`MicomPowerManager.getPowerStatus()` 6·7·0xff) 들어오는 `C(false)`만 저장하지 않습니다. 시동이 켜진 채 다른 음원으로 바꾸면 그대로 저장됩니다.
- **시험:** `tests/clustertext-test.sh`, `tests/nowplaying-test.sh` 통과, 빌드 통과. DiPO 메서드는 이름(난독화된 이름 포함)과 시그니처로 찾고, 없으면 그 기능만 꺼지고 로그를 남깁니다.
- **차량 확인 (11-10 22:47 부팅, 22:51 수집)**
  - 훅 다섯 개가 모두 걸렸고 오류·크래시는 없습니다.
  - 계기판: `cluster: CarPlay song popup shows "artist - title"`(22:48:28).
  - 통화 상태: `Iap2SvcTelephonyStartCallState`는 true, `Iap2SvcTelephonyStartUpdates`는 false(거절)였지만 통화 상태는 들어왔습니다(`onReceiveCallStatus` 2→3→4→0).
  - 통화 버튼:
    - 통화 없음: 카플레이 전화 열림(22:48:37).
    - 수신 벨 + 짧게: `HookSwitch`, 받기(22:49:53, 상태 3→4).
    - 통화 중 + 짧게: `Drop`, 끊기(22:49:56).
    - 수신 벨 + 길게: `Drop`, 거절(22:50:13).
  - 음성 버튼:
    - 짧게: `ButtonDown`/`ButtonUp`으로 시리가 열림(22:48:43).
    - 시리가 열린 채 다시 짧게: 시리가 닫힘(iPhone 동작).
    - 길게: 누르는 동안 말하기(22:49:17–20, 길게 누름 플래그 이벤트는 모드가 삼켜 `ButtonDown`이 두 번 나가지 않음).
    - 순정 음성인식은 켜지지 않았습니다.
  - 음악: 이 부팅의 첫 연결은 이전 버전이 저장한 값 때문에 `Audio TAKE: UserInitiated`였습니다. 카플레이 음악을 켜자 `setCpAudioLastMode value = true`로 저장됐고(22:48:26), 같은 부팅의 다음 연결은 `NiceToHave`였습니다. 시동 끄기 때의 `C(false)` 차단은 아직 차에서 확인하지 못했습니다(이 시험에 ACC OFF가 없음).
  - 블루투스 자동 연결 재시도(`BTCMSM_HANDLE_AUTOCONNECTION_IN_DISCONNECTED`, 5초마다)는 근처에 없는 다른 등록 기기를 찾는 순정 동작이고 0.2.1과 관계없습니다.
  - 사용자가 화면으로 확인: 계기판 팝업의 "아티스트 - 제목", 통화 버튼, 음성 버튼, 순정 통화 팝업 모두 정상.
- **배포:** v0.2.1 정식 릴리스(카플레이 모드 0.2.1, 동기화 패키지는 0.2.0 그대로). 음악 자동 재생(`audio_resume`)은 차량 확인 전으로 적고 기본으로 켜 두었습니다. 시동을 껐다 켜는 시험에서 `CarPlay audio given up at ACC off: kept`와 `Audio TAKE: NiceToHave`를 확인할 예정입니다.


## 44. 다른 차종용 차량 정보 수집 USB (2026-11-10)

- 목적: 다른 Gen5W 차 주인이 차량 정보를 모아 GitHub 이슈로 올리면, 이 프로젝트를 옮길 수 있는지 판단합니다([CARINFO.md](CARINFO.md), 이슈 양식 `car-info.yml`).
- `usb/carinfo/`는 읽기만 하고, `CARINFO-<차종>-<지역>.txt`를 씁니다. 수집 항목은 다음과 같습니다.
  - 플랫폼(Gen5W인지)
  - NEMESIS 패키지와 `app_process` 해시
  - 순정 Wi-Fi 모듈 유무
  - Wi-Fi·프로젝션 기능 파일
  - 카플레이 관련 순정 파일 18개의 md5를 EV6 국내형 260902 값과 비교한 결과
  - USB 장치, `/data` 남은 공간
- 빈 파일 `CARINFO-FILES`를 두면 EV6와 다른 파일을 분석용으로 복사합니다. 공개 금지입니다.
- 만들면서 알게 된 것
  - 순정 Wi-Fi 모듈 정보(`[Feature] … HW Variant(N)`, 38절)는 부팅 로그에만 남습니다. 그런데 `logcat -d`는 시스템 버퍼에 마지막 약 30초만 남아(MicomD 줄이 많음), 부팅 43~60초 뒤에 꽂은 USB로는 볼 수 없었습니다. 예전에 이 줄을 본 것은 동기화 패키지의 진단 logcat이 부팅 때부터 기록했기 때문입니다.
  - 순정 `WifiService.dump()`가 같은 줄을 언제든 출력합니다. 그래서 `dumpsys wifi`에서 이 줄만 골라냅니다. 덤프에는 주변 Wi-Fi 목록도 있어서 다른 줄은 남기지 않습니다.
  - KitKat 기본 도구에는 `head`·`tail`이 없습니다. 파이프 끝에 두면 오류 없이 결과가 비어 버리므로, 줄 고르기는 셸 반복문으로 합니다(1·2판의 실수).
- 차량 확인: EV6에서 3판이 모든 항목을 정상으로 냈습니다(23:47). `Hardware(not supported), HW Variant(3)`, 카플레이 파일 18개 모두 같음이었고, 개인정보는 없었습니다.


## 45. 아이폰 두 대, ★ 키로 카플레이 지도 (2026-11-12, 모드 0.2.2·0.2.3 시험판)

- **아이폰 두 대일 때 (예상, 차량 미확인)**
  - 카플레이는 한 번에 한 대입니다.
  - 시동 때는 블루투스 관리자(BTCM)가 먼저 연결한 아이폰(`IbtcmGetHfpConnectedDevice`)의 블루투스 iAP2가 먼저 열려 카플레이가 됩니다.
  - 다른 한 대는 순정 BTCM이 블루투스 전화·오디오로 연결합니다. 11-10 로그에서도 카플레이 중에 다른 등록 기기를 5초마다 연결하려 했습니다(`btcmIsSameCarPlayDevice`, `btcmGetPriorityDevice`).
- **통화 버튼 (`call_key_phone`)**
  - 다른 폰의 블루투스(핸즈프리) 통화는 DiPO의 카플레이 통화 목록에 없습니다. 그래서 0.2.1은 그 통화 중에도 통화 버튼으로 카플레이 전화를 열 수 있었습니다(그 키가 DiPO로 오는 경우).
  - 0.2.2는 DiPO가 쓰는 블루투스 통화 상태(`BluetoothHfDevice.getMobisBTStatus(10)`, DiPO의 `getBtCallStatus()`)가 0이 아니면 순정에 맡깁니다.
  - 11-10 로그의 카플레이 통화 두 번 동안 이 값은 계속 0이었습니다. 0이 아니면 블루투스 통화로 봅니다.
  - DiPO 도우미 객체와 그 `BluetoothHfDevice` 필드는 난독화된 이름이 아니라 타입으로 찾습니다(가짜 클래스로 호스트 확인).
- **브리지**
  - 0.2.1까지는 카플레이 중에 다른 아이폰의 블루투스 iAP2가 열리면 `sAddr`(현재 폰)를 그 폰으로 바꿨습니다. 동작에는 영향이 없었지만, 그 폰의 블루투스가 끊기면 "카플레이 중 블루투스 끊김" 처리로 들어갔습니다.
  - 0.2.2는 그 폰을 `sNextAddr`로 따로 둡니다.
  - 무선 세션이 끝나면 다음 순서로 시도합니다(`resume(true)`). 방금 끝난 폰은 다시 부르지 않습니다.
    1. 같은 폰의 iAP2가 열려 있으면 그 폰
    2. 기다리던 폰의 iAP2가 열려 있으면 그 폰
    3. 차 블루투스에 붙은 다른 아이폰이 있으면 그 폰에 iAP2 연결 요청
  - 유선 카플레이가 끝났을 때는 예전대로 같은 폰만 봅니다(`onUsbGone`).
- **★ 키 "Apple CarPlay 지도"**
  - HMG-API의 ★ 키 동작은 액티비티 실행이나 브로드캐스트만 되고 추가 값(extra)은 못 넘깁니다. 그래서 모드 브로드캐스트 `hmgapi.mods.wireless.CARPLAY_MAPS`를 DiPO 안의 모드가 받습니다.
  - 받으면 DiPO 순정 ★ 키 바로가기(`DIPO_CUSTOM_SHORTCUT`)에 `CarPlayMode=1`을 붙여 다시 보냅니다.
  - DiPO의 바로가기 수신기는 이 값을 `DipoActivity`로 넘깁니다(`Z(mode)`). `updateDisplay` 1은 `displayMap()`, 즉 `requestUI("maps:")`입니다.
  - 어떤 지도 앱을 보여줄지는 iPhone이 정합니다. 카플레이 미연결, 화면 꺼짐, 긴급 모드는 순정 바로가기 그대로입니다.
- **시험:** 빌드 통과, 블루투스 상태 조회 호스트 확인, `nowplaying`·`clustertext`·`apsync` 시험 통과. 동기화 패키지는 v0.2.0과 같은 파일입니다. 차에서는 아직 확인하지 않았습니다.
- **0.2.2 차량 확인 (11-12 09:57 부팅, 10:00 수집)**
  - 설치 실패 세 번은 설치 USB의 모드 패키지 파일이 깨져 있었기 때문입니다. 크기는 같고 CRC 오류가 났습니다. 다시 써서 설치됐습니다.
  - NEMESIS 스토어 설치는 `manager/update.log`에 `store install … rc=1`만 남기고 설치 스크립트 출력은 남기지 않습니다. `type=install` USB는 출력을 `usb-handler.log`에 남깁니다.
  - `mods: loaded wireless-carplay-kr 0.2.2`, ★ 항목 5개(HMG-API, NEMESIS, Apple CarPlay, Apple CarPlay 지도, 뮤직 무드램프). 오류는 없었습니다.
  - 카플레이 밖에서 ★ 키: `ACTION_SHORTCUT_DIPO_CUSTOM` → `updateDisplay() mode: 1` → `displayMap()` → `requestUI() : maps:`로 지도가 열렸습니다(09:58:03 등).
  - 카플레이 화면이 이미 떠 있을 때 ★ 키: `ACTION_SHORTCUT_DIPO_CUSTOM`만 남고 `updateDisplay`가 없었습니다. 순정 수신기는 맨 위 액티비티가 `DipoActivity`이면(`i/e.d(context, "…DipoActivity")`, `getRunningTasks(1)`) `Z(mode)`를 부르지 않습니다.
  - 같은 상태에서 통화 버튼(09:58:38)은 모드가 `DipoActivity`를 직접 열어 `updateDisplay() mode: 2`가 됐습니다.
- **0.2.3:** ★ 키를 받았을 때 맨 위가 `DipoActivity`이면, 통화 버튼처럼 `DipoActivity`에 `CarPlayMode=1`을 직접 넘깁니다. 아니면 0.2.2처럼 순정 바로가기를 씁니다.
- **0.2.3 차량 확인과 배포:** 사용자가 카플레이 안팎에서 ★ 키로 지도 화면이 열리는 것을 확인했습니다(11-12). v0.2.3 정식 릴리스입니다(카플레이 모드 0.2.3, 동기화 패키지는 0.2.0 그대로, 0.2.2는 배포하지 않음). 블루투스 통화 확인과 아이폰 두 대 동작은 두 번째 폰이 없어 차에서 확인하지 못했습니다.


## 46. HUD 곡 정보와 앨범아트, HUD에 아티스트가 두 번 가던 문제 (2026-11-12, 모드 0.2.4~0.2.6)

- **HUD 곡 정보**
  - HMG-API에는 HUD 곡 정보 기능이 없습니다. 계기판·HUD 쪽 기능은 길안내뿐입니다.
  - 순정 `ClusterService.updateClusterWithArtistInfo`가 HUD에 제목과 아티스트를 따로 보냅니다(`updateFileNameWithArtist`, `TP_TxHandleCon_H_UHUD_202`).
  - 카플레이(DIPO)도 0.1.13부터 이 경로로 나갑니다(11-10 22:50:35 `filename is Drip … artistName is 에이티즈`, `isTPModeValidity ----> true`).
  - HUD가 실제로 그리는지는 HUD·계기판 소프트웨어 쪽 일입니다.
- **앨범아트:** 순정 코드의 앨범아트 경로는 세 가지이고, 계기판·HUD(CAN 글자 패킷)로 가는 이미지 경로는 없습니다.
  - DiPO가 헤드유닛 홈 화면 AV 위젯에 보내는 것. 무선 카플레이에서도 동작합니다(11-10 22:50:35 `update AVWidget ALBUMART data size : 25646`).
  - 안드로이드 오토 수신기(`HKMC_GPM`, `com.google.android.projection.sink`)
  - 미국 HD 라디오(`HDAlbumArtMain`)
- **HUD에 아티스트가 두 번 가던 문제 (0.2.1~0.2.3)**
  - `ClusterLastInfo`는 계기판에 보낸 마지막 줄을 `lastTitle`로 저장합니다.
  - 오디오 전원 상태가 돌아올 때(`restoreAvPowerStatus` → `restoreClusterInfo`) 이 값을 아티스트와 함께 HUD에 다시 보냅니다.
  - 그래서 0.2.1부터 HUD가 "에이티즈 - Drip" + "에이티즈"를 받았습니다(11-10 22:50:44 `restoreClusterInfo()::mode = DIPO, … title = 에이티즈 - Drip`).
- **0.2.4**
  - 모드가 계기판 줄을 만들 때 그 줄과 원래 제목을 기억합니다.
  - HUD로 가는 `updateFileNameWithArtist`에 그 줄이 그대로 오면 원래 제목으로 바꿉니다(`ClusterText.hudTitle`).
  - 처음 보낼 때(원래 제목), 다른 곡의 줄, 원래 "A - B" 꼴인 제목은 그대로 둡니다.
  - 호스트 시험 6개를 추가했습니다(`tests/clustertext-test.sh`). 차에서는 아직 확인하지 않았습니다.
- **HUD "앨범아트" 칸 (11-12 21:50 수집)**
  - 사용자 확인: HUD에 앨범아트 칸이 있고, 순정 음원은 그림이 나오지만 카플레이는 비어 있습니다.
  - 순정 USB 음악의 곡 넘김(21:49:53)에서 순정이 보낸 것은 두 가지뿐이었습니다. 이미지 전송은 없었습니다.
    - `updateClusterWithArtistInfo::mode = USB Audio` → HUD로 제목·아티스트 글자(`updateFileNameWithArtist`)
    - 음원 종류 코드(`getOpState::mode = USB Audio, opstate = 101`)
  - 순정 미디어 앱(BT 오디오, USB 음악, 스트리밍, MediaGate)의 앨범아트는 헤드유닛 홈 위젯·분할 화면용 방송으로만 갑니다(`com.hkmc.audio.btaudio.widgetupdate`, `artwork_raw_image`). 런처·분할 화면·MediaGate·미디어 앱 어디에도 HUD로 이미지를 보내는 코드는 없습니다.
  - 따라서 HUD 그림은 HUD가 음원 종류 코드로 정하는 것으로 봅니다. 확인된 코드는 USB 101, 지니 스트리밍 1, 카플레이(DIPO) 110입니다(`ClusterService.getOpState`). 카플레이 코드에는 그림이 없는 것으로 보입니다.
  - 카플레이를 다른 음원 코드로 보내면 그림은 나올 수 있습니다. 하지만 계기판·HUD에 다른 음원으로 표시되므로 하지 않습니다.
  - 0.2.4의 HUD 수정은 이 수집에서 동작할 기회가 없었습니다(`restoreClusterInfo` 없음). 곡이 바뀔 때 HUD 제목은 정상입니다.
- **0.2.5 시험판: 카플레이를 다른 음원으로 알리기 (`hud_source`, 선택 설정)**
  - `ClusterService.getOpState(mode)`의 순정 표(음원 모드 → 상태값)에서 확인한 값입니다.
    - FM 17, AM 20, 블루투스 8, USB 음악 101, iPod 97, 음악(`MUSIC`) 12, 안드로이드 오토(`GPM`) 111, 카플레이(`DIPO`) 110
    - 스트리밍 계열(`MUSICSTREAMING`·`GENIESTREAMING`·`MELONSTREAMING`) 86. 로그에는 지니 스트리밍이 1로 찍혔습니다.
  - 시험판은 DIPO일 때 이 값을 iPod 97(기본), USB 101, 블루투스 8 중 하나로 바꿉니다. "carplay"를 고르면 순정 110 그대로입니다.
  - HUD가 그 음원의 그림을 그리는지, 계기판·HUD의 음원 이름이 함께 바뀌는지 차에서 봅니다.
- **0.2.5 차량 결과 (11-12 22:04 수집):** 모드가 DIPO의 상태값을 iPod 97로 바꿨습니다(`CarPlay told to the cluster and HUD as ipod (state 97)`). 헤드유닛은 곡 정보 패킷을 그대로 보냈습니다(`updateFileNameWithArtist`, `updateFilename`, `isTPModeValidity ----> true`).
  - 그런데 **계기판 곡 팝업과 HUD 곡 정보가 모두 사라졌습니다**(사용자 확인).
  - 계기판·HUD는 다른 경로(오디오 모드 신호)로 아는 현재 음원과 이 상태값이 맞아야 곡 정보를 표시하는 것으로 봅니다.
  - 음원 신호까지 바꾸면 차의 오디오 경로에도 영향을 줄 수 있어 하지 않습니다. HUD의 카플레이 그림 칸은 순정 그대로 둡니다.
- **0.2.6:** 0.2.5의 `hud_source`를 빼고 0.2.4와 같은 내용으로 되돌렸습니다(HUD 제목 수정 포함).
- **0.2.6 차량 확인과 배포:** 0.2.5 시험 뒤 계기판 팝업이 한동안 뜨지 않았습니다. 사용자가 차를 완전히 껐다 켠 뒤 계기판 팝업과 HUD 곡 정보가 모두 정상인 것을 확인했습니다(11-12). 계기판은 헤드유닛과 따로 재시작되므로, 시험 때의 음원 상태가 남아 있던 것으로 봅니다. v0.2.6 정식 릴리스입니다(카플레이 모드 0.2.6, 동기화 패키지는 0.2.0 그대로, 0.2.4·0.2.5는 배포하지 않음).

## 47. AR HUD 화살표와 카플레이 회전 (2026-11-14, 모드 0.2.7·0.2.8)

- **질문:** HUD에 방향은 잘 나오는데, AR HUD는 순정 내비일 때 화살표가 실제 도로 위에서 움직입니다. 카플레이도 가능한가.
- **처음 추정(틀림):** 순정 프레임워크에 HUD가 내비에 ADAS 지도 정보를 요청하는 항목(`Navigation$HANDSHAKING_RX.HUD_REQUIRED_ADASMAP_MSG`)이 있고, 순정 내비(`HKMC_Navi_ExSL`, `sendClusterADAS20`)가 ADASIS v2 데이터를 보내므로 AR 화살표에 지도 정보가 필요하다고 봤습니다. 로컬 HMG-API 1.0.2 사본만 보고 "다른 프로젝트에는 없다"고도 했습니다.
- **실제:** 무선 모드가 HMG-API에서 별도 저장소(Open-HMG/hmgapi-wireless-cp-aa)로 옮겨진 뒤, 2.2.0-beta.1에 안드로이드 오토용 `tbt_standard`가 들어갔습니다(AwsomeFox, HMG-API PR #75, 미국 아이오닉 5 260507 AR HUD).
  - 순정 내비는 AR 모드에서 ADASIS·지도 데이터를 보내지 않았습니다.
  - AR HUD는 `updateTBTInfo`가 순정 `Navigation.DisplayType`(TURN 13 + 45° 단위 각도, U_TURN 31, FORK_2 25, EXIT_RIGHT/LEFT 17/18, 회전교차로 32/33)일 때만 화살표를 움직입니다. 폰용 아이콘(64 이상)은 그리기만 하고 움직이지 않습니다.
  - 순정 내비는 교차로 약 457 m 안에서만 자기 형식을 보내고, 거리 막대 `(100 - 진행률) / 10`(×10, 90 → 10)를 함께 보냅니다. 옆길 비트는 0이어야 합니다(우리 모드는 이미 0).
  - 계기판의 채워지는 거리 막대는 트랩 프레임(`updateTBTTrapInfo`의 `barGraphLevel`)에서 그리며, 제한속도와 같은 프레임이라 아직 어느 쪽도 보내지 않습니다(HMG-API 연결 지점 4개가 더 필요).
- **국내형 펌웨어 확인:** `Navigation$DisplayType` 값이 같습니다(TURN 13, U_TURN 31, FORK_2 25, EXIT 17/18, 32/33, ARRIVED 3). 순정 카플레이(DiPO)는 `updateTBTInfo`·교차로·목적지 이름만 보내고, 모드가 HUD 거리·다음 회전·차로를 더합니다.
- **T map이 보내는 것 (11-09 이후 로그):** 다음 회전까지 거리(항목 10, 미터), 회전 종류 3·1·2·13·14·12·23·4·49·53. 출구 각도는 없고, 차로 메시지는 0건입니다. 회전교차로는 종류 0 + junction 1 + 출구 각도로 와서 지금도 아이콘이 없습니다.
- **0.2.7 시험판 (설정 `tbt_standard`, 기본 꺼짐):** `CarTurns.standard()`가 457 m 안에서 카플레이 회전을 순정 형식으로 바꿉니다.
  - 직진 → TURN 0; 좌·우회전 → TURN 270/90(출구 각도가 있으면 45° 단위); 약간·급 좌우 → 315/45, 225/135; 유턴 → U_TURN 270; 왼쪽·오른쪽 유지 → FORK_2 270/90; 고속도로 출구 → EXIT_LEFT/RIGHT; 회전교차로 아이콘 → 32 + 아이콘 방향; 목적지 20 m 안 → ARRIVED.
  - 457 m 밖과 HUD 회전 목록은 지금처럼 아이콘입니다.
  - 로그: 시작 때 설정 상태 한 줄, 순정 형식으로 바뀐 회전마다 한 줄(`CarPlay: car format #N: maneuver type … -> type … dir … at … m, bar …`, 처음 30개와 50번째마다), 세션 끝 요약에 개수.
  - 호스트 시험 41개(`tests/carturns-test.sh`).
- **0.2.7 차량 결과 (11-14 15:11 수집):** 사용자는 증강현실 모드에서 좌·우회전, 유턴, 회전교차로를 지났고, 평소 아이콘 TBT만 나왔습니다. 그런데 로그를 보면 14:47~15:02의 모든 부팅에서 설정이 `off`로 읽혔습니다(`… (AR HUD, tbt_standard): off`). 15:02~15:11 주행(543개 업데이트, 54개 회전) 동안 순정 형식은 한 번도 나가지 않았습니다. HMG-API는 설정 저장을 로그에 남기지 않아서, 앱에서 켜지 않은 것인지 저장이 안 된 것인지는 알 수 없습니다.
- **0.2.8 시험판:** 0.2.7과 같고, `tbt_standard`의 기본값만 켜짐입니다. 앱 조작 없이 시험하기 위한 판입니다. 배포할 때의 기본값은 시험 결과를 보고 정합니다.
- **0.2.8 차량 결과 (11-14 15:34 수집): AR HUD 화살표가 동작합니다(사용자 확인).**
  - 부팅 때 `tbt_standard: on, within 457 m`로 읽혔습니다. 15:28~15:34 주행(대부분 네이버지도, 잠시 T map)에서 회전 14번을 순정 형식으로 보냈습니다.
    - 약간 좌회전(49) → TURN 315
    - 우회전(2) → TURN 90
    - 좌회전(1) → TURN 270
    - 유턴(4) → U_TURN 270
  - 오류는 없었습니다. 국내형 EV6(260902)의 AR HUD도 미국 아이오닉 5처럼 회전 종류·각도·거리 막대만으로 화살표를 움직이는 것으로 봅니다.
  - 같은 회전이 몇 m 앞에서 다시 기록된 줄이 있습니다(`#9`·`#10`이 60 ms 간격으로 같은 값). 앱이 같은 회전을 새 번호로 다시 보낸 것이고, 표시와는 상관없습니다.
  - 이번 주행에 없었던 것: 왼쪽·오른쪽 유지(FORK_2), 고속도로 출구, 회전교차로, 목적지 도착.
- **배포:** v0.2.8 정식 릴리스입니다. 카플레이 모드 0.2.8(차에서 확인한 판과 서명만 다름), 동기화 패키지는 0.2.0 그대로이고, 0.2.7은 배포하지 않았습니다. 같은 변환을 HMG-API 무선 모드(Open-HMG/hmgapi-wireless-cp-aa)에도 카플레이용으로 제안합니다.

## 48. 호출 버튼이 카플레이 전화를 열지 않던 세션 (2026-11-15, 모드 0.2.9 시험판)

- **증상:** 사용자 보고 "업데이트 이후 전화 버튼으로 카플레이 전화 진입이 안 됨"(11-15).
- **로그 (11-10~11-14 수집분의 호출 버튼 입력 전부):** 실패한 입력은 모두 `keys: call button: DiPO's (no call state updates)`였습니다. 0.2.1부터 통화 상태 수신(`Bridge.sCallState`)이 켜진 세션에서만 버튼을 가로챘고, 꺼져 있으면 순정 DiPO로 넘겼습니다. 순정은 통화가 없으면 HookSwitch를 보내고, 아이폰은 이를 무시합니다. 통화 상태는 카플레이 채널 iAP2의 식별(알림 0) 때만 켜지는데, 그 식별이 없던 세션이 세 가지였습니다.
  - **11-12 08:45 (0.2.3):** 아이폰이 블루투스 iAP2를 끝까지 유지해서 카플레이 채널로 넘어가지 않았습니다(`handover` 줄 없음). 경로 안내는 블루투스 iAP2로 왔습니다. 이 세션은 곡 정보(NowPlaying)도 켜지지 않았습니다. 버튼 4번 모두 실패했습니다.
  - **11-14 14:48 (0.2.7 설치 직후):** 블루투스가 끊겨 카플레이 채널로 넘어갔고(comp=5), iAP2 서버가 링크 동기 3개(6·26·9바이트)를 보냈습니다. 그러나 아이폰이 답하지 않아 식별이 오지 않았습니다. 버튼 2번 모두 실패했습니다.
  - **11-14 10:45:** 통화 상태가 켜지기 0.6초 전에 눌렀습니다. 2.5초 뒤 다시 누른 것은 성공했습니다.
- **0.2.8 세션 (11-14 15:27~):** 통화 상태가 정상적으로 켜졌습니다. 이 로그에는 그 뒤 호출 버튼 입력이 없습니다. 사용자가 보고한 실패가 위 세 경우 중 어디에 해당하는지는 새 로그로 확인해야 합니다. 0.2.6→0.2.8 변경(AR HUD 회전)은 호출 버튼 코드를 건드리지 않았습니다.
- **통화 판단:** DiPO의 `co()`(isCPCalling)는 `getCallStatus() != 0`(통화 상태 수신의 상태) 또는 `getPhoneCall() == 1`입니다. 뒤쪽은 카플레이 세션 자체의 모드(DiPOMode, `onModeChanged … phoneCall`)라서 iAP2가 필요 없습니다. 11-10 22:49:48 착신 시험에서 iAP2 통화 상태(울림 2)가 온 뒤 70 ms 만에 phoneCall이 0 → 1이 됐습니다. 즉 울릴 때부터 통화로 잡힙니다.
- **0.2.9 시험판:** 통화 상태 수신이 꺼져 있어도 버튼을 가로챕니다. 판단 기준은 같습니다: 카플레이 통화 모드 또는 통화 상태, 텔레매틱스 통화, 발신자 목록, 다른 폰의 블루투스 통화 중 하나라도 있으면 순정 DiPO가 처리하고, 없으면 카플레이 전화를 엽니다.
  - 로그: 통화 상태 없이 열면 `keys: call button with no call: CarPlay Phone (no call state updates: CarPlay's call mode says no call)`, 순정으로 넘기면 끝에 `, no call state updates`가 붙습니다.
- **남은 것:** 통화 상태가 없는 세션에서 통화 중에 버튼을 누르면 여전히 순정처럼 HookSwitch가 가서 통화가 대기 상태가 됩니다(0.2.1 이전과 같음). 블루투스 iAP2로 남는 세션에서도 통화 상태와 곡 정보를 켜는 것은 따로 다룰 일입니다.
- **11-15 10:27 수집 로그:**
  - **10:08 세션 (0.2.8):** 사용자가 보고한 실패입니다. 카플레이는 10:08:00에 시작했지만, 아이폰이 블루투스 iAP2를 약 2분 유지하다 10:09:55에야 카플레이 채널로 넘어갔습니다. 그 사이 10:08:11~10:09:23에 누른 12번은 모두 `DiPO's (no call state updates)`였습니다. 통화 상태는 넘어간 직후(10:09:57)에 켜졌습니다. 11-12 08:45와 같은 경우입니다.
  - **10:25 세션 (0.2.9, 요약의 설치 버전 0.2.9):** 6초 만에 카플레이 채널로 넘어갔고, 0.4초 뒤에 누른 버튼이 카플레이 전화를 열었습니다(`with no call: CarPlay Phone`, 통화 상태가 켜진 경로). 사용자도 전화 진입이 된 것을 확인했습니다. 통화 상태 없이 여는 새 경로(`… CarPlay's call mode says no call`)는 이 로그에 아직 없습니다.
  - DiPO의 통화 상태 초기값은 0입니다(`DipoModeManager.mCallStatus`, 생성자에서 0). 그래서 통화 상태 수신이 없을 때 `co()`는 카플레이 통화 모드만 봅니다. 11-10 로그의 `mCallStatus : -1`은 DipoService 자체의 다른 필드입니다.
- **배포:** v0.2.9 정식 릴리스입니다(11-15). 카플레이 모드 0.2.9(차에서 확인한 판과 서명만 다름), 동기화 패키지는 0.2.0 그대로입니다.

## 49. 동글 추가 확인: ipTIME A3000mini (RTL8812BU)와 AX900MINI의 칩 (2026-11-15)

- **차량 확인 (11-15, 사용자):** ipTIME A3000mini로 무선 카플레이가 동작합니다. 구성은 usbwifi.hotspot(`88x2bu` v5.8.7.1) + apsync 0.2.0 + 모드 0.2.8/0.2.9입니다. 동글 설정은 기본값입니다(`rx_ampdu=auto`, `txpath=driver`, `rtw_rf_path` 기본값 = 2T2R).
- **동글:** USB id `0bda:b812`이고 CD-ROM 단계가 없습니다. AP는 `rtwlan0`에 뜹니다.
- **11-15 10:27 수집 (부팅 세 번):**
  - **10:07 부팅 (모드 0.2.8):** 카플레이 세션 162초. 10:10:43에 `Keep alive thread timeout`으로 끝났습니다. 같은 순간 블루투스 iAP2도 오류 상태(`eioErrState`)였고, 재연결 없이 10:13에 시동이 꺼졌습니다. 그 앞 logcat과 샘플러 기록은 남지 않아 원인은 확인하지 못했습니다. 폰이 차를 벗어난 경우와 맞습니다.
  - **10:23 부팅:** 모드 0.2.9 설치 USB가 하나뿐인 데이터 포트에 꽂혀 있어 동글이 없었습니다(HMG-API 업데이트 화면, `/storage/usb0` 마운트). 동글 문제가 아닙니다.
  - **10:24 부팅 (모드 0.2.9):** AP 송출 18.8초, 아이폰 Wi-Fi 접속 20.2초, 카플레이 세션 45.8초(블루투스 대기), 화면 50.5초. 103초 동안 끊김과 화면 타임아웃 없이 이어졌고, 로그 수집 때문에 동글을 뽑아서 끝났습니다. 중간에 화면이 22초 꺼진 것은 사용자 조작입니다(`takeScreen` UserInitiated, timeout 아님).
- **링크 (10:24 부팅 샘플러, 카플레이 아이폰 `.10`):**

  | 항목 | A3000mini | 참고: 29절 불량 RTL8812BU |
  |---|---|---|
  | 아이폰 핑 | 30/30 응답(동글을 뽑던 회차 제외), 평균 4.6 ms | 50~93% 손실 |
  | 신호 | RSSI -30 dBm | |
  | 전송 속도 | 동글→아이폰 MCS11~15, 아이폰→동글 MCS14~15 (2스트림, HT20) | 1T2R에서 MCS4~5 |
  | 동글 송신 (`tx_stat`, 30초 구간) | 1531건 중 retry 741, 실패 0 / 3090건 중 retry 588, 실패 0 | retry 60~83%, 실패 6% |
  | 수신 | 95초 동안 41.9 MB, 5초 평균 중앙값 4.5 Mbit/s(최대 8.1), 오류 0, 드롭 1 | |

  - `.11`은 트래픽이 거의 없는 두 번째 기기로, 핑에 답하지 않습니다(절전). AX900MINI 세션에서도 같습니다.
  - 수신 속도는 화면 변화량에 따라 달라집니다. 주행 중 길안내였던 11-14 AX900MINI 세션(중앙값 11~12 Mbit/s)과는 조건이 달라 비교하지 않습니다.
- **판단:** A3000mini는 정상입니다. 29절의 끊김은 그 동글 개체의 송신 하드웨어 문제이고, RTL8812BU 칩 문제가 아닙니다. 다만 세션이 짧아(162초, 103초) 긴 주행의 안정성은 아직 확인하지 않았습니다.
- **AX900MINI의 칩:** 11-10 22:51 이후 수집분(11-12, 11-14 포함)에서 동글이 부팅 9.5초에 바로 `0bda:b831`로 잡혔습니다. CD-ROM 단계와 apsync의 꺼내기 기록은 없습니다. 사용자도 RTL8831BU로 확인했습니다. AX900UA와 같은 칩이지만, ZeroCD(가상 CD-ROM)는 칩이 아니라 제품의 설정이라 AX900MINI에는 없습니다.
- **AP 준비 시간** (dmesg 부팅 후 경과, 동글을 꽂은 채 시동):

  | 동글 | 인식 | 인터페이스 up | AP 송출 |
  |---|---|---|---|
  | A3000mini | 9.6초 | 16.6초 | 18.8초 |
  | 29절 RTL8812BU | 9.4초 | 16.4초 | 18.6초 |
  | AX900MINI (5회) | 9.5~9.7초 | 16.4~16.8초 | 19.2~19.5초 |
  | AX900UA (2회) | 9.5 → CD 꺼내기 → 12.9초 / 9.6 → 13.0초 | 18.6 / 22.1초 | 21.3 / 24.7초 |

  - usbwifi 데몬은 `sys.boot_completed` 뒤에 AP를 올립니다. 그래서 인터페이스 up(약 16.5초)은 칩과 관계없이 부팅 완료 시점이 정합니다.
  - 인터페이스 up → AP 송출(데몬의 고정 대기 2초 + hostapd)은 `88x2bu` 2.24/2.26초, `8851bu` 2.57~2.80초(8회)입니다. 약 0.4초의 실제 드라이버 차이입니다.
  - CD-ROM 단계 자체는 3.3~3.4초입니다(3회). AP는 2~5초 늦어지는데, 데몬이 CD 동글에서 도는 1초 간격 대기 루프가 더해지기 때문입니다.
  - 카플레이 시작은 블루투스 대기 때문에 부팅 후 45~50초입니다. 그래서 이 차이들은 실사용에 영향이 없습니다.
- **남은 것:** A3000mini로 15~25분 주행해서 세션 길이(`Dur=`)와 샘플러(최근 60분)를 비교하는 일입니다. 디버그 logcat(5 MB)은 약 4분이면 차므로, 긴 주행의 끊김 여부는 동글을 뺄 때 찍히는 세션 길이로 봅니다.

## 50. NEMESIS 1.17.3, HMG-API 1.1.0, 자체 드라이버 구성 (2026-12-11, ev6kr.usbap 0.1.0·모드 0.3.0, 차량 시험 전)

- **바꾼 이유:**
  - NEMESIS 1.17.x는 HMG-API 1.1.0 이상과 함께 써야 합니다.
  - usbwifi.hotspot(HKG_5W_USB_Wlan)에는 라이선스가 없어 고칠 수도 묶어 배포할 수도 없습니다. 그래서 핫스팟을 우리 드라이버로 옮겼습니다.
- **HMG-API 1.1.0 영향(모드):**
  - 코드와 `mod.json`을 바꿀 필요가 없습니다. `v1.1.0` 태그로 컴파일되고, 서명·NEMESIS 포장도 1.1.0의 도구를 씁니다.
  - 1.1.0에는 국내형 260902 맵이 들어 있습니다("probed"). 차에서 *Check the map on this car*를 통과해야 훅이 켜집니다(`state/map-check.json`).
  - 부팅 보호 장치: 연속 6번(`hook/starts`), 또는 한 부팅 안에서 3번(`hook/boot`) 빨리 끝나면 훅이 꺼집니다. trylog 16판의 `EV6KR-HOOKS-RESET`은 둘 다 초기화합니다.
  - 휴대폰망 차단(`HMGAPI_CELL`)은 모드 앱과 HMG-API 서비스만 대상입니다. 카플레이 모드는 휴대폰망을 쓰지 않습니다.
  - 모드 0.3.0은 HMG-API의 `wireless-carplay-aa`를 `conflicts`로 두었습니다. 같은 순정 부분을 바꾸는 NEMESIS 패키지 8개(HMG-API의 것, JMK Wireless AutoPlay 계열)는 `nemesis_conflicts`로 두었습니다.
- **핫스팟 `ev6kr.usbap`(NEMESIS 서비스, HMG-API 불필요):**
  - 이전 HMG-API 모드 `usb-hotspot-kr`의 서비스를 NEMESIS 패키지(형식 1.2)로 옮겼습니다.
  - 드라이버 둘을 함께 넣고, 부팅 때 동글보다 먼저 모두 올립니다. 동글은 `.ids`로 어느 드라이버 것인지 찾습니다.
  - `8851bu`(fofajardo/rtl8851bu v1.19.10)는 이번에 처음 빌드했습니다. 88x2bu와 같은 수정에 더해 송신 경로의 station 찾기 NULL 가드를 넣었고, 동시 모드를 꺼 인터페이스를 하나로 했습니다. 인자는 `rtw_country_code=KR`과 NAPI/GRO 끄기이고, `/proc` 항목은 건드리지 않습니다(usbwifi.hotspot 빌드로 확인한 상태와 같게 A-MPDU는 드라이버 기본).
  - `88x2bu`는 이전 빌드와 sha256까지 같습니다.
  - 재부팅 보호: 드라이버를 올린 부팅이 3분 안에 끝나고 2분 안에 다음 부팅이 시작되는 일이 두 번 이어지면 드라이버를 끕니다. 패키지의 Launch로 다시 켭니다.
  - hostapd 설정에 `country_code=KR`을 넣었습니다(채널 설정 실패 대비). 방화벽 규칙은 넣지 않고 로그에만 남깁니다(본 적 있는 순정 정책은 ACCEPT).
- **설치:** USB 설치기(`usb/install/`)가 모두 처리합니다.
  - 지우는 것: ev6kr.usbap.sync, usbwifi.hotspot, 이전 `usb-hotspot-kr`
  - 설치하는 것: `ev6kr.usbap`, 모드 패키지
  - 바꾸기 전에 멈추는 경우: NEMESIS 1.17 미만, HMG-API 없음, 다른 무선 카플레이 패키지가 있음. 이때는 아무것도 바꾸지 않습니다.
  - 되돌리기: `ev6kr.usbap`을 지우고, Package Store의 usbwifi.hotspot과 ev6kr.usbap.sync 0.2.0을 설치합니다(0.2.0은 다시 빌드해도 릴리스와 같은 파일).
- **차에서 볼 것(단계별):**
  1. 핫스팟만: Launch 상태, `insmod.log`, `hostapd.log`, `boots`, dmesg의 `chplan:0x4B`(8851bu)
  2. 카플레이 연결
  3. 동글 뽑기와 30분 넘는 주행

## 51. 8851bu가 AX900MINI를 시작하지 못함 (2026-12-12 차량, ev6kr.usbap 0.1.0 → 0.1.1)

- **증상:**
  - 설치와 맵 확인, 두 드라이버 적재는 정상이었습니다(srcversion 일치, 재부팅 없음, 보호 장치 꺼짐 없음).
  - 동글(0bda:b831)은 USB에 잡혔습니다. 하지만 `8851bu`의 probe가 칩 시작 단계에서 실패해 인터페이스가 생기지 않았습니다. 다시 꽂아도 같았습니다.
  - dmesg: `rtw_hal_mac_hal_fast_init : mac_status 1!` → `rtw_phl_preload from efuse failed` → `rtw_hw_init Failed!`
- **알아낸 것(소스 기준):**
  - `hal_fast_init`의 하위 단계는 전원 켜기, HCI, DMAC 준비, USB 준비, 펌웨어 내려받기입니다.
  - 이 가운데 1을 돌려주는 곳은 펌웨어 내려받기의 USB 송신(`PLTFM_TX` → `RTW_HAL_STATUS_FAILURE` = 1)뿐입니다. 1은 오류 표의 `MACPFCB`가 아닙니다.
  - 송신 버퍼 풀(URB 256, H2C 264)은 충분합니다. 그래서 `usb_submit_urb` 실패이거나, 앞선 전송의 완료 오류로 장치가 '제거됨' 표시된 경우일 가능성이 큽니다. 다만 차 로그로 확인하지는 못했습니다.
  - 실패한 단계를 알려 주는 `[MAC] [ERR]...` 줄은 남지 않았습니다. 실패 직후 MAC 디버그 덤프(모든 디버그 포트)가 커널 로그 128 KB를 넘게 찍어 그 줄을 밀어냈습니다. trylog 16판의 dmesg 필터에도 `PHL`/`[MAC]`이 없었습니다.
  - usbwifi.hotspot의 8851bu(같은 동글로 동작 확인)와 비교했습니다. 소스 버전(v1.19.10-78)과 컴파일러(GCC 4.7)는 같습니다.
    - 그쪽 빌드: 디버그 로그 끔, MP 끔, NAPI 컴파일 안 함, 동시 모드 켬
    - 우리 빌드: 디버그 로그 켬, MP 켬, NAPI는 컴파일하고 인자로 끔, 동시 모드 끔
    - MP를 끄면 upstream 시험 코드가 컴파일되지 않습니다(`_get_hex_from_string`). MAC 디버그 패키지를 통째로 끄면 HAL이 컴파일되지 않습니다.
- **0.1.1에서 바꾼 것(원인 확인용, 고친 것은 아님):**
  - `8851bu`(srcversion 901D059425E98EFF115A3E6): 칩 시작(`hal_init`/`hal_fast_init`) 실패 때의 전체 MAC 덤프를 뺐습니다. 단계별 오류 줄과 짧은 펌웨어 내려받기 실패 덤프는 남깁니다.
  - 서비스: 드라이버가 동글을 시작하지 못하면 그 시점의 드라이버 커널 로그(`PHL:`/`RTW:`/`[MAC]` 줄)를 `/data/local/ev6kr_usbap/driver-start.log`에 남깁니다. 다시 시도한 뒤의 로그는 `driver-retry.log`입니다. 이 파일들은 재부팅 뒤에도 남습니다.
  - trylog 17판: dmesg 필터에 `phl`/`[mac]`을 더했습니다. 전체 커널 로그(`dmesg-all.txt`, 시리얼 줄 제외)와 위 두 파일도 가져옵니다.
- **다음:** 0.1.1의 `driver-start.log`에서 실패한 단계(`[ERR]fwdl ...`, `[ERR]pwr_switch ...` 등)를 보고 고칠 곳을 정합니다.
  - 그동안 A3000mini(`88x2bu`)로 나머지 구성(핫스팟, 카플레이)을 따로 확인할 수 있습니다.

## 52. 원인: 모듈과 차량 커널의 구조체 모양이 달랐음 (2026-12-12 23:58 수집, ev6kr.usbap 0.1.1 → 0.1.2)

- **0.1.1의 `driver-start.log`:** 동글은 부팅 9.7초에 잡혔습니다. 전원 켜기와 efuse·칩 정보 읽기(USB 제어 전송)는 정상이었습니다. 펌웨어 내려받기의 **첫 USB 송신**이 곧바로 실패했고, 세 번 다시 해도 같았습니다.
  - `hal_pltfm_tx fail` → `__fwhdr_download: PLTFM_TX fail` → `fwdl_phase1 fail` → `Retry FWDL count 1..3`
  - 커널 USB 쪽 메시지는 없었습니다. 그래서 전송이 장치까지 가기 전에, 모듈 안이나 `usb_submit_urb()` 입구에서 거부된 것입니다.
- **원인:** 차량 커널 설정에는 `CONFIG_ARCH_DMA_ADDR_T_64BIT=y`(64비트 `dma_addr_t`)가 있습니다. kernel.org 트리에서 `olddefconfig`를 돌리면 이 심볼이 지워집니다(kernel.org에서는 LPAE만 켜는 숨은 심볼).
  - 직접 재 보니 우리 빌드의 `struct urb`는 `complete`가 120, 크기가 124였습니다. 차량 설정대로면 132와 136입니다.
  - 모듈 안의 `usb_fill_bulk_urb()`(인라인)는 완료 함수를 120에 씁니다. 차량 커널은 132를 읽어 NULL을 보고, `usb_submit_urb()`가 `-EINVAL`을 돌려줍니다.
  - 레지스터 읽기·쓰기는 커널 함수(`usb_control_msg`)가 URB를 채우므로 영향이 없었습니다. 그래서 칩 정보까지는 읽혔습니다.
  - 같은 방식으로 지워진 `CONFIG_PINCTRL`은 `struct device`의 `devt`를 4바이트 옮깁니다. 이전 빌드의 usbfs 차단 수정은 엉뚱한 필드의 비트를 바꾸고 있었습니다. `CONFIG_ZONE_DMA`도 지워졌습니다.
  - 이전 88x2bu 자체 빌드도 같은 준비 방식이었습니다. 21절의 `Could not set channel for kernel driver`(펌웨어가 없으니 채널 설정 실패)도 이것으로 설명됩니다.
  - usbwifi.hotspot의 드라이버는 차량 설정을 그대로 생성 헤더에 넣어 빌드했으므로 문제가 없었습니다(빌드 스크립트의 방식만 확인했고, 코드는 가져오지 않았습니다).
- **고친 것(0.1.2):**
  - `driver/carconfig.py`(새로 작성): 차량 설정에서 `=y`이고 kernel.org Kconfig에도 있는 심볼을 Kconfig 조각으로 만들어, `olddefconfig`가 지우지 않게 합니다. 차량의 `=y` 1,046개 중 889개가 유지되고, 남은 5개는 구조체와 관계없습니다(driver/README).
  - 다시 빌드한 8851bu는 `complete`/`context`를 132/128에 씁니다(이전 120/116).
  - 두 드라이버에 `MODULE_INFO(ev6kr_kernel, "car-config")`를 넣어 srcversion을 바꿨습니다. 8851bu `687CF491320186364C80B7A`, 88x2bu `09855404C6D07FDBA65C0F1`. 로그에서 새 빌드가 올라왔는지 구별할 수 있습니다.
  - 0.1.1의 진단(전체 MAC 덤프 생략, `driver-start.log`)은 그대로 둡니다.
- **차에서 볼 것:** 설치 뒤 재시작이 꼭 필요합니다. 이전 모듈이 커널에 남아 있으면 새 모듈을 올릴 수 없습니다.
  - `insmod.log`/trylog 요약의 srcversion이 위 값인지
  - 동글 시작(`rtwlan` 인터페이스), 핫스팟, 카플레이 연결
  - 동글 뽑기: 이제 실제로 동작하는 드라이버로는 처음입니다

## 53. 자체 드라이버로 첫 무선 카플레이, 시동 뒤 카플레이 지도 (2026-12-13, ev6kr.usbap 0.1.2·모드 0.3.0 → 0.3.1)

- **수집:** 00:19(스틱을 일찍 빼서 요약만 남음)와 00:20. 0.1.2 설치 뒤 재시작(00:17:08 부팅), AX900MINI.
- **드라이버와 핫스팟:**
  - 새 빌드가 올라왔습니다(srcversion 8851bu `687CF491320186364C80B7A`, 88x2bu `09855404C6D07FDBA65C0F1`).
  - 부팅 9.7초에 동글(`0bda:b831`)이 잡혔고, 펌웨어 내려받기와 칩 시작을 지나 10.4초에 `rtwlan0`이 생겼습니다. 52절의 `struct urb` 수정이 맞았습니다.
  - 00:17:24 hostapd, 00:17:27 핫스팟(5 GHz 149번, 20 MHz, WPA2). 부팅 28.9초에 iPhone 접속과 4-way handshake, 00:17:42 DHCP(순정 dnsmasq, 67번 포트).
  - 핫스팟 시작 때 `rtw_hal_mac_delete_key : mac status 57`과 `MDL_ID(77)_FAIL - MSG_EVT_ID=74`(PHL 일반 모듈의 보안 키 명령)가 여러 번 나옵니다. hostapd가 빈 키 자리를 지우는 것이고, 암호화와 통신은 정상이었습니다.
- **카플레이:** 00:17:36 블루투스 iAP2, 00:17:44 무선 세션(부팅 36초). 00:18:26 ★ 키 지도, 00:18:28 통화 버튼으로 카플레이 전화, 00:18:32 카플레이 화면에서 ★ 키 지도, 00:18:35부터 음성 버튼 시리가 모두 모드 로그에 남았습니다.
- **동글 뽑기:** 00:19:00(부팅 110초) 핫스팟과 카플레이가 떠 있을 때 뽑았습니다. 세션이 00:19:01에 끝났고, 헤드유닛은 재부팅 없이 계속 동작했습니다(로그 수집 때 같은 부팅, 215초 이상).
  - `rtw_phl_wifi_role_free`에서 `role_stop failed` 경고(WARN 스택)가 나옵니다. 장치가 이미 없어 명령이 버려진 것입니다.
  - `hal_bcn_deinit`에서 "Call rtw_vmfree in atomic"(spin_lock_bh 안에서 vfree)가 나옵니다. 드라이버가 스스로 찍는 경고입니다. 3.18의 `vfree()`는 `in_interrupt()`(softirq가 꺼진 상태 포함)이면 해제를 작업 큐로 미루므로 문제가 되지 않습니다.
  - 9차 수집 때의 재부팅(이전 88x2bu 빌드)과 달리, 이번 8851bu 빌드로는 버텼습니다. 88x2bu(A3000mini)는 아직 확인하지 않았습니다.
- **작은 것:** 0.1.1에서 0.1.2로 올릴 때 `another 8851bu driver is loaded (srcversion 901D…; usbwifi.hotspot's?)`가 나왔습니다. 이전 빌드(우리 0.1.1)가 커널에 남아 있다는 뜻이고, 재시작 뒤에는 사라졌습니다.
- **모드 0.3.1: 시동 뒤 첫 무선 연결 때 카플레이 지도 (`auto_maps`, 기본 켬, 재시작 후 적용)**
  - 순정 DiPO는 무선 카플레이가 연결돼도 화면을 바꾸지 않습니다(음악만 이어 재생, 11-15 로그의 `goHomeRequestMusicStart`).
  - 0.3.1은 시동 뒤 첫 무선 세션이 시작되고 3초 뒤, ★ 키 "Apple CarPlay 지도"와 같은 경로(`openMaps`: 순정 ★ 바로가기에 `CarPlayMode=1`, 카플레이 화면이 앞에 있으면 `DipoActivity`에 직접)로 지도를 엽니다.
  - **언제 켜지나:** DiPO가 헤드유닛과 함께 시작될 때(전원 뒤 5분 안), 그리고 세션이 ACC off(전원 상태 6·7·0xff, `audio_resume`과 같은 판단)에서 끝났을 때입니다. 주행 중 다시 연결될 때는 화면을 바꾸지 않습니다. DiPO만 다시 시작된 경우도 켜지지 않습니다.
  - **기다리는 경우(최대 2분, 1초마다 확인):**
    - 시동 직후 안내 화면을 아직 확인하지 않음: DiPO의 바로가기도 이때는 무시합니다(`hP()`: `ro.product.opt.stepofspec` ≥ 50, 이 차는 110; `ix()`: `sys.boot.confirm_screen`). 11-15 로그에서는 세션 시작 때 이미 확인된 상태였습니다.
    - 후진 카메라(`com.hkmc.mode.ModeManager.isRearViewOn()`), 전방·주행 중 후방 카메라(`com.hkmc.pgs.PgsManager`): DiPO가 쓰는 것과 같은 프레임워크 API입니다.
    - 화면 꺼짐(`ModeManager.isScreenOn()`): DiPO의 바로가기는 이때 화면만 켜고 지도로 가지 않습니다.
  - 2분이 지나면 이번 시동에서는 열지 않습니다. 세션이 그 전에 끝나거나, 차가 꺼진 상태(ACC off)에서 연결된 세션이면 다음 연결 때 다시 시도합니다.
  - 무선만입니다. 유선 카플레이는 순정 그대로입니다.
  - 2026-12-13 사용자가 USB 설치기(ev6kr.usbap 0.1.2 유지, 모드 0.3.0 → 0.3.1)로 설치하고 동작을 확인했습니다. 수집한 로그는 없습니다. 로그 줄: `keys: first connection after the car was switched on: CarPlay maps`, 기다릴 때 `keys: CarPlay maps at the first connection waits: …`.
