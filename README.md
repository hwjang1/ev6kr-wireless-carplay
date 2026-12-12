# EV6 KR 무선 카플레이 (USB Wi-Fi)

무선 모듈(Wi-Fi 칩)이 없는 **국내형 기아 EV6**(`CVEV.KOR`, 펌웨어 260902, Gen5W 표준형 내비)에서
**USB 무선랜카드 핫스팟**으로 **무선 애플 카플레이**를 쓰기 위한 패키지 모음입니다.
핫스팟은 두 가지 구성 중 하나로 띄웁니다.
- **자체 드라이버 구성(0.3.0부터 기본)**: 이 저장소의 NEMESIS 패키지 `ev6kr.usbap` 하나. 드라이버를 이 저장소에서 빌드하고, usbwifi.hotspot이 필요 없습니다([hotspot/README.md](hotspot/README.md)).
- **이전 구성(대안)**: NEMESIS 패키지 `usbwifi.hotspot` + 동기화 패키지 `ev6kr.usbap.sync`
HMG-API의 `wireless-carplay-aa` 모드(미국·캐나다 EV6/아이오닉 5용)를 국내형 EV6와 USB 동글 핫스팟에 맞게 옮겼습니다.
다른 차종은 [차량 정보 수집 안내](docs/CARINFO.md)대로 정보를 모아 이슈로 올려 주시면, 대상이 되는지 검토해 답변합니다.

> [!WARNING]
> **모든 사용은 본인 책임입니다.** 이 저장소는 현대자동차·기아·현대모비스·Telechips·Apple과 관계없는 비공식 개인 프로젝트이며, 어떤 보증도 하지 않습니다.
> 설치하면 헤드유닛의 시스템 설정을 바꾸고 순정 라이브러리를 메모리에서 패치합니다. 함께 설치하는 HMG-API는 `/system/bin/app_process`를 교체합니다.
> 이로 인해 생기는 **헤드유닛·차량의 고장, 부팅 불가, 순정 기능 오작동, 데이터 손실, 보증·무상수리 거부, 법규 위반 등 모든 결과는 설치한 사람이 책임집니다.** 작성자와 기여자는 책임지지 않습니다.
> 설치 전에 [면책](#면책)과 [의존 프로젝트](#의존-프로젝트와-제약)를 읽어 주세요.

> **작업 중 (2026-12-13): 0.3.x, 차에서 첫 확인.** NEMESIS 1.17.3과 HMG-API 1.1.0에 맞췄습니다.
> - **차에서 확인 (2026-12-13, AX900MINI):** 자체 드라이버 핫스팟, 무선 카플레이 연결, ★ 키 지도·통화 버튼·음성 버튼, 핫스팟이 떠 있을 때 동글 뽑기(재부팅 없음)([53절](docs/ANALYSIS.md)). 긴 주행, AX900UA, A3000mini는 아직입니다.
> - 핫스팟은 자체 드라이버 패키지 `ev6kr.usbap` 0.1.2입니다. 드라이버는 AX900UA·AX900MINI용 `8851bu`와 A3000mini용 `88x2bu`이고, usbwifi.hotspot은 더 쓰지 않습니다.
> - 드라이버 때문에 재부팅이 이어지면 드라이버를 스스로 꺼 두는 보호 장치가 있습니다.
> - 설치는 USB 설치기 하나로 합니다(이전 핫스팟 제거, 두 패키지 설치).
> - 카플레이 모드 0.3.0: HMG-API 1.1.0으로 빌드했습니다. 다른 무선 카플레이 패키지와 함께 설치되지 않도록 표시했고, HUD 안내 시작 때 빈 화면 보완(0.2.10 시험분)을 넣었습니다.
> - 카플레이 모드 0.3.1: 시동 뒤 첫 무선 연결 때 카플레이 지도 화면으로 바로 갑니다(설정 `auto_maps`, 기본 켬, [53절](docs/ANALYSIS.md)). 설치와 동작을 사용자가 차에서 확인했습니다(2026-12-13).
> - 차에서 단계별로 시험합니다: 핫스팟만 → 카플레이 → 동글 뽑기·긴 주행. 확인될 때까지 usbwifi.hotspot 구성으로 되돌릴 수 있게 둡니다.

> **v0.2.9 (2026-11-15) 정식 릴리스. 기존 구성(`usbwifi.hotspot` + `ev6kr.usbap.sync` + 카플레이 모드)과 ipTIME AX900UA·AX900MINI(RTL8831BU), A3000mini(RTL8812BU) 동글로 무선 카플레이가 동작합니다.**
> - **차에서 확인:** 시동 뒤 자동 연결, 24분·39분 주행 중 끊김 없음, 화면과 소리, 차 LTE를 공유하지 않는 순정 방식(iPhone은 자기 셀룰러 사용)([31](docs/ANALYSIS.md)·[35](docs/ANALYSIS.md)·[42절](docs/ANALYSIS.md)).
> - **0.2.9 (카플레이 모드만, [48절](docs/ANALYSIS.md)):** 통화가 없을 때 통화 버튼이 카플레이 전화를 열지 않던 세션이 있던 문제를 고쳤습니다.
>   - 아이폰이 카플레이 연결 뒤에도 한동안(길게는 2분) 블루투스로 통신하는 동안에는 모드가 아이폰의 통화 상태를 받지 못합니다. 0.2.8까지는 그동안 버튼을 순정 처리에 넘겼고, 순정은 통화가 없으면 아무것도 하지 않았습니다.
>   - 이제 카플레이 자체의 통화 모드(벨이 울릴 때부터 켜짐)로 통화 여부를 판단해, 통화가 없으면 언제든 카플레이 전화를 엽니다. 벨이 울릴 때와 통화 중에는 지금처럼 순정이 받기·끊기를 처리합니다.
>   - 차에서 확인: 0.2.9에서 통화 버튼으로 카플레이 전화가 열림. 통화 상태를 받기 전 구간에서 여는 경로는 로그로 아직 확인하지 못했습니다.
> - **0.2.8 (카플레이 모드만, [47절](docs/ANALYSIS.md)):** 카플레이 길안내로 **AR HUD 화살표**가 움직입니다.
>   - 교차로 약 450 m 안에서 회전을 순정 내비 형식(회전 종류·각도·거리 막대)으로 보냅니다. 설정 `tbt_standard`, 기본 켬.
>   - 차에서 확인: 우회전, 좌회전, 약간 좌회전, 유턴(네이버지도, T맵). 갈림길, 고속도로 출구, 회전교차로, 도착은 아직 확인하지 못했습니다.
>   - 형식은 HMG-API 무선 모드의 안드로이드 오토용(AwsomeFox, 미국 아이오닉 5)을 따랐고, 카플레이용 변환을 새로 만들었습니다. 0.2.7은 시험판이라 배포하지 않았습니다.
> - **0.2.6 (카플레이 모드만, [46절](docs/ANALYSIS.md)):** HUD 곡 정보에 아티스트가 두 번 나오던 문제 수정(0.2.1부터, 오디오를 껐다 켤 때 등). HUD에는 카플레이 곡의 제목·아티스트가 나오지만, HUD의 그림 칸은 카플레이일 때 비어 있습니다(순정이 카플레이용 그림을 두지 않음).
> - **0.2.3 (카플레이 모드만, [45절](docs/ANALYSIS.md)):**
>   - ★ 버튼 설정에 **"Apple CarPlay 지도"** 추가. 카플레이 안이든 밖이든 누르면 카플레이 지도 화면으로 바로 갑니다(어느 지도 앱을 보여줄지는 iPhone이 정함)
>   - 다른 폰에 블루투스 전화가 와 있으면 통화 버튼을 순정 처리에 맡김(카플레이 전화를 열지 않음)
>   - 아이폰이 두 대일 때 카플레이 중인 폰을 다른 폰이 밀어내지 않고, 카플레이 폰이 내리면 다른 아이폰으로 이어 연결(차에서 아직 확인 전)
> - **0.2.1 (카플레이 모드만):** 핸들 버튼과 계기판을 카플레이에 맞췄습니다([43절](docs/ANALYSIS.md)). 모두 HMG-API 앱의 모드 설정에서 하나씩 끌 수 있습니다.
>   - 계기판 곡 팝업: "아티스트 - 제목"
>   - 통화 버튼: 벨이 울릴 때 짧게 받기·길게 거절, 통화 중 짧게 끊기(전에는 보류가 됨), 통화가 없으면 카플레이 전화 열기. 무선에서도 통화 상태를 받아 순정 통화 팝업이 뜹니다
>   - 음성 버튼: 카플레이 연결 중에는 짧게 눌러도 시리(길게 누르면 누르는 동안 말하기)
>   - 시동을 다시 켰을 때 카플레이 음악이 이어서 재생되게(차에서 아직 확인 전)
> - **0.2.0:** 차에서 확인한 0.1.13과 코드가 같고, 진단 로그만 기본으로 꺼 두었습니다([42절](docs/ANALYSIS.md)). 로그 파일은 크기와 개수가 제한되고, `/data` 공간이 부족하면 진단 로그가 저절로 멈춥니다([41절](docs/ANALYSIS.md)).
> - **모드 기능도 0.1.13까지 차에서 확인:**
>   - 클러스터·HUD 길안내: T맵(0.1.11의 아이콘 보강 포함), 네이버지도(앱 CarPlay 설정의 HUD 스위치를 켠 뒤, [36절](docs/ANALYSIS.md))
>   - 블루투스가 준비되면 바로 카플레이 시작(0.1.12, [37절](docs/ANALYSIS.md))
>   - 무선에서도 곡 정보 표시, 다음·이전 곡 포함(0.1.13, [39절](docs/ANALYSIS.md))
>   - ★ 키로 카플레이 열기
> - RTL8812BU 동글 한 개는 송신부 불량으로 링크가 계속 끊겼습니다([29절](docs/ANALYSIS.md)). 같은 칩의 ipTIME A3000mini는 정상 동작합니다([49절](docs/ANALYSIS.md)).
>
> 아래 [알려진 제약](#알려진-제약과-미확인-사항)을 먼저 읽어 주세요.

## 다운로드

[릴리스 페이지](https://github.com/hwjang1/ev6kr-wireless-carplay/releases)에서 받습니다. 지금 판은 **v0.2.9**입니다. 아래 링크는 늘 최신 릴리스를 받습니다.

| 파일 | 용도 |
|---|---|
| [`ev6kr-wireless-carplay-nemesis.zip`](https://github.com/hwjang1/ev6kr-wireless-carplay/releases/latest/download/ev6kr-wireless-carplay-nemesis.zip) | **설치용.** USB 최상위에 풀고 꽂으면 NEMESIS에 두 패키지가 나옵니다([설치 순서](#설치-순서) 5단계). 같은 파일이 버전이 붙은 이름(`ev6kr-wireless-carplay-0.2.0-mod0.2.9-nemesis.zip`)으로도 있습니다 |
| [`ev6kr-preflight-usb.zip`](https://github.com/hwjang1/ev6kr-wireless-carplay/releases/latest/download/ev6kr-preflight-usb.zip) | 설치 전 점검 USB(1단계) |
| [`ev6kr-trylog-usb.zip`](https://github.com/hwjang1/ev6kr-wireless-carplay/releases/latest/download/ev6kr-trylog-usb.zip) | 문제가 생겼을 때 로그 수집 USB(8단계) |
| [`ev6kr-carinfo-usb.zip`](https://github.com/hwjang1/ev6kr-wireless-carplay/releases/latest/download/ev6kr-carinfo-usb.zip) | 다른 차종 지원 요청용 차량 정보 수집 USB([안내](docs/CARINFO.md)) |
| [`SHA256SUMS.txt`](https://github.com/hwjang1/ev6kr-wireless-carplay/releases/latest/download/SHA256SUMS.txt) | 받은 파일 확인용: `shasum -a 256 -c SHA256SUMS.txt` |

USB 메모리는 FAT32나 exFAT로 포맷하고, zip은 **안의 내용물**을 USB 최상위에 풉니다. `packages/` 안의 zip은 풀지 마세요.

0.3.0부터는 USB 설치기 `ev6kr-wireless-carplay-usbap<버전>-mod<버전>-usb.zip` 하나로 설치합니다([설치 순서](#설치-순서)). 위 표는 v0.2.9 릴리스 기준입니다.

이 저장소 밖에서 따로 받아 설치할 것: [NEMESIS](https://github.com/xwtk/hmg_nemesis) 1.17.3, [HMG-API](https://github.com/Open-HMG/HMG-API) 1.1.0, 그리고 USB 무선랜 동글(확인된 것은 ipTIME AX900UA, AX900MINI, A3000mini). 이전 구성으로 쓸 때만 [usbwifi.hotspot](https://github.com/GRT47/HKG_5W_USB_Wlan)도 받습니다. 조건과 제약은 [의존 프로젝트와 제약](#의존-프로젝트와-제약)을 보세요.

## 동작 원리

무선 카플레이 연결 순서와 각 단계를 맡는 부분:

| 단계 | 내용 | 담당 |
|---|---|---|
| 1 | iPhone ↔ 헤드유닛 블루투스, iAP2(SPP) 세션 | **브리지**(이 모드, DiPO 안에서 실행): 순정에는 블루투스 iAP2 데이터를 iAP2 서버로 넘기는 부분이 없음 |
| 2 | iAP2로 iPhone에 Wi-Fi 정보(SSID·비밀번호) 전달 | 순정 iAP2 서버. 순정 설정 `ConnectivitySSID`/`ConnectivityPSK`를 보냄. `persist.sys.iap2.wifi=t` 필요(이 모드가 설정) |
| 3 | iPhone이 헤드유닛 핫스팟 접속 | **USB 동글 핫스팟**: **`ev6kr.usbap`**가 순정 카플레이 SSID·비밀번호·5GHz 채널로 hostapd를 띄움(이전 구성에서는 `ev6kr.usbap.sync`가 usbwifi.hotspot 설정을 맞춤) |
| 4 | Wi-Fi로 카플레이 세션 | 순정 카플레이 라이브러리(국내 V039는 Wi-Fi 세션 자체 지원). 인터페이스 이름 판별 1곳만 1바이트 메모리 패치(이름표에 없는 인터페이스 = 동글의 `rtwlanN`을 Wi-Fi로 판정) |

자세한 분석 근거는 [docs/ANALYSIS.md](docs/ANALYSIS.md)에 있습니다.

## 구성

| 경로 | 내용 |
|---|---|
| [apsync/](apsync/) | NEMESIS 패키지 **`ev6kr.usbap.sync`**: USB 핫스팟(`usbwifi.hotspot`의 `config/hotspot.conf`)의 `AP_SSID`·`AP_PASS`·`AP_HW_MODE`·`AP_CHANNEL`을 순정 카플레이 핫스팟 설정(`/data/misc/wifi/softap.conf`)에 맞춤. 30초마다 확인, 바뀌면 USB 핫스팟 재시작. 제거 시 원래 값 복원 |
| [hotspot/](hotspot/) | NEMESIS 패키지 **`ev6kr.usbap`**(자체 드라이버 구성, NEMESIS 1.17+): 우리 드라이버를 부팅 때 올리고, 순정 hostapd·dnsmasq로 순정 카플레이 SSID·비밀번호의 핫스팟을 띄움. 동글 분리·재연결 감시, 재부팅 보호, 진단·튜닝 포함. Launch: 상태 보기 |
| [driver/](driver/) | 동글 드라이버 빌드와 Gen5W 수정(**GPL-2.0**): `8851bu`(RTL8851BU/8831BU), `88x2bu`(RTL8812BU/8822BU, morrownr v5.13.1). 차량의 `/proc/config.gz`로 빌드. 드라이버별 인자는 [driver/modules.txt](driver/modules.txt) |
| [usb/install/](usb/install/) | USB 설치기: usbwifi.hotspot·ev6kr.usbap.sync(와 이전 `usb-hotspot-kr`)를 지우고 `ev6kr.usbap`과 카플레이 모드를 설치·업데이트. 결과는 `CARPLAY-INSTALL-LOG.txt` |
| [shared/rtwlan.sh](shared/rtwlan.sh) | 두 구성이 함께 쓰는 동글 쪽 코드: 수신 backlog, netsample, 디버그 logcat, 송신 경로·전력 조정 |
| [mod/](mod/) | HMG-API 모드 **`wireless-carplay-kr`**(NEMESIS 패키지 `hmgapi.wireless-carplay-kr`): 블루투스 브리지, 카플레이 기능 플래그·설정값, 클러스터/HUD 길안내, 무선 오디오 포맷, 인터페이스 이름 패치, 계기판 곡 정보, 핸들 통화·음성 버튼 |
| [maps/kia/ev6/kor/260902/](maps/kia/ev6/kor/260902/) | 국내형 EV6 260902의 HMG-API 훅 맵(이름만, 앱 코드 없음). 모드가 쓰는 지점 전부 매핑됨(0.2.1에서 system_server의 `framework.hkmc_loader` 두 지점 추가) |
| [usb/preflight/](usb/preflight/) | 설치 전 점검 USB(읽기 전용): `EV6KR-PREFLIGHT.txt` |
| [usb/driver-reset/](usb/driver-reset/) | (이전 구성) usbwifi.hotspot을 원래 드라이버(v5.8.7.1)로 되돌리는 USB(덮어쓰기 파일 제거 + 지금 드라이버 보고), 실행 뒤 재부팅 |
| [usb/wifi-check/](usb/wifi-check/) | 순정 Wi-Fi를 한 번 켜서 내장 Wi-Fi 모듈이 있는지 확인하는 USB(시험용, 결과는 토스트와 `EV6KR-WIFICHECK.txt`, [ANALYSIS 38절](docs/ANALYSIS.md)). 블루투스·USB가 잠시 끊길 수 있어 끝나면 헤드유닛 재시작 |
| [usb/trylog/](usb/trylog/) | 연결 시도 뒤 로그 수집 USB: `EV6KR-TRYLOG/`(HMG-API 로그, 동기화·진단 로그, USB 핫스팟 로그, 엔진 상태). 휴대폰 이름·주소가 들어갈 수 있어 공개하지 마세요 |
| [usb/carinfo/](usb/carinfo/) | 다른 차종으로 옮길 수 있는지 보는 정보 수집 USB(읽기 전용, NEMESIS만 필요): `CARINFO-<차종>-<지역>.txt`에 플랫폼, 순정 Wi-Fi 모듈 유무, 카플레이 관련 파일이 EV6 국내형 260902와 같은지(md5)를 적음. 빈 파일 `CARINFO-FILES`를 두면 다른 파일을 분석용으로 복사(제조사 파일이라 공개 금지). 사용법은 [docs/CARINFO.md](docs/CARINFO.md) |
| [tools/build.sh](tools/build.sh) | 빌드: `dist/`에 NEMESIS 패키지·서명된 모드 생성(`build/`·`dist/`는 저장소에 올리지 않음, 아래 [빌드](#빌드)) |
| [tests/apsync-test.sh](tests/apsync-test.sh) | `ev6kr.usbap.sync` 차량 밖 시험 |
| [tests/hotspot-test.sh](tests/hotspot-test.sh) | `ev6kr.usbap` 서비스·Launch·재부팅 보호 차량 밖 시험 |
| [tests/install-test.sh](tests/install-test.sh) | USB 설치기 차량 밖 시험 |
| [tests/nowplaying-test.sh](tests/nowplaying-test.sh), [tests/clustertext-test.sh](tests/clustertext-test.sh) | 카플레이 모드의 곡 정보·통화 상태 시작 시점, 계기판 곡 문구 시험(JDK 필요) |

## 의존 프로젝트와 제약

이 저장소만으로는 동작하지 않습니다. 아래 프로젝트가 필요하며, 각 프로젝트의 라이선스·동작·업데이트가 이 저장소의 배포 조건과 동작을 제약합니다.

| 프로젝트 | 쓰는 곳 | 필요한 때 | 라이선스·제약 |
|---|---|---|---|
| [NEMESIS](https://github.com/xwtk/hmg_nemesis) (xwtk) 1.17.3 | 모든 패키지의 설치, 백그라운드 서비스 실행. `ev6kr.usbap`은 1.17 이상 필요 | 차에 먼저 설치 | AGPL-3.0. 이 저장소는 NEMESIS를 설치하지 않습니다. NEMESIS 1.17.x는 HMG-API 1.1.0 이상과 함께 씁니다 |
| [HMG-API](https://github.com/Open-HMG/HMG-API) 1.1.0 | 카플레이 모드의 엔진(훅, 기능 플래그, 네이티브 패치). 빌드할 때 옆 클론에서 `v1.1.0` 태그를 꺼내 읽음(`HMGAPI_TAG`, `HMGAPI_DIR`) | 차에 설치, 빌드 | AGPL-3.0. 이 저장소는 HMG-API의 파생물이라 **AGPL-3.0을 따릅니다**(배포하거나 네트워크로 제공하면 소스 공개). 국내형 260902 맵은 1.1.0에 들어 있지만, 이 차에서 *Check the map on this car*를 통과해야 훅이 켜집니다. 설치 시 `app_process`를 교체합니다 |
| HMG-API `wireless-carplay-aa` 2.1.0 (VysseCodes) | [mod/](mod/)의 바탕 코드 | 빌드 | AGPL-3.0. 바꾼 부분은 [NOTICE.md](NOTICE.md) |
| [usbwifi.hotspot](https://github.com/GRT47/HKG_5W_USB_Wlan) (GRT47, HKG_5W_USB_Wlan) | 이전 구성의 동글 드라이버와 핫스팟 | 이전 구성으로 되돌릴 때만 | **라이선스 파일이 없어** 코드를 복사하지 않습니다. `ev6kr.usbap.sync`는 실행 중에 그 설정 파일의 키 몇 개만 바꿉니다. `AUTO_UPDATE=1`이면 LTE로 스스로 업데이트되어 동작이 바뀔 수 있습니다(2026-11-08 하루에 세 번 바뀜) |
| [morrownr/88x2bu-20210702](https://github.com/morrownr/88x2bu-20210702) (Realtek v5.13.1), [fofajardo/rtl8851bu](https://github.com/fofajardo/rtl8851bu) (Realtek v1.19.10) | `ev6kr.usbap`의 동글 드라이버([driver/](driver/)) | 빌드 | GPL-2.0. [driver/](driver/)와 빌드된 `.ko`는 GPL-2.0이며, 패키지의 `modules/`에 출처(`SOURCE.txt`)와 패치를 함께 둡니다 |
| AOSP `arm-eabi-4.7`, Linux 3.18.24(kernel.org) | 드라이버 빌드 툴체인과 커널 소스 | 빌드(Docker) | 첫 빌드 때 내려받음 |
| JDK, Android SDK(`android.jar`, `d8`), python3, zip, rsvg-convert | 패키지 빌드 | 빌드 | — |
| 순정 펌웨어 `CVEV.KOR.0000.V039.001.260902` | 모드·레시피·훅 맵의 대상 | 차 | 이 펌웨어 전용입니다. 레시피는 순정 바이트의 해시를 확인하므로, 서비스센터 업데이트 등으로 펌웨어가 바뀌면 패치가 적용되지 않습니다. 제조사 파일은 저장소에 없습니다 |
| USB 무선랜 동글(5GHz AP 지원 Realtek) | 핫스팟 | 차 | `ev6kr.usbap`: RTL8851BU/8831BU, RTL8812BU/8822BU(각 드라이버의 `.ids`). 이전 구성: usbwifi.hotspot이 지원하는 것. 동작을 확인한 동글: ipTIME AX900UA·AX900MINI(RTL8831BU), ipTIME A3000mini(RTL8812BU) ([49절](docs/ANALYSIS.md)) |
| HMG Leafia Plus(`wireless.carplay.aa`) | — | **함께 설치 불가** | HMG-API와 같이 설치되지 않으므로 먼저 제거합니다 |
| 다른 무선 카플레이 패키지(HMG-API `wireless-carplay-aa`, JMK Wireless AutoPlay 등) | — | **함께 설치 불가** | 같은 순정 부분을 바꿉니다. 모드 0.3.0의 `conflicts`·`nemesis_conflicts`로 함께 설치되지 않고, USB 설치기는 이런 패키지가 있으면 아무것도 바꾸지 않고 멈춥니다 |

## 설치 순서

0.3.0(자체 드라이버 구성) 기준입니다. v0.2.9를 usbwifi.hotspot 구성으로 설치하는 방법은 [v0.2.9의 README](https://github.com/hwjang1/ev6kr-wireless-carplay/blob/v0.2.9/README.md#설치-순서)를 보세요.
동글은 동작을 확인한 **ipTIME AX900UA**·**AX900MINI**(RTL8831BU)나 **ipTIME A3000mini**(RTL8812BU)를 권장합니다. 처음에 CD-ROM으로 잡히는 동글(AX900UA)은 핫스팟 패키지가 CD를 꺼내 무선랜으로 바꿉니다(약 3초).

1. **점검**: 릴리스의 `ev6kr-preflight-usb.zip`을 USB 최상위에 풀고(또는 [usb/preflight/](usb/preflight/)의 두 파일을 복사) → 꽂고 "예" → `EV6KR-PREFLIGHT.txt`의 `[STOP]` 항목을 먼저 해결.
2. **Leafia·다른 무선 카플레이 제거**: NEMESIS Manager → My Packages에서 *HMG Leafia Plus*(`wireless.carplay.aa`), JMK Wireless AutoPlay 같은 다른 무선 카플레이 패키지를 Uninstall → 재시작.
3. **HMG-API 1.1.0**: NEMESIS를 올리기 **전에**, 지금 NEMESIS(1.16.x)에서 HMG-API 1.1.0을 **업데이트로** 설치 → 재시작.
   - HMG-API 1.0.2를 먼저 지우지 마세요. NEMESIS 1.17.x는 HMG-API 1.1.0 이상과만 함께 씁니다.
   - 점검에서 `app_process`가 "모르는 빌드"로 나오면 설치 프로그램이 거부합니다. 진행하려면 USB에 빈 파일 `HMGAPI/FORCE`를 두어야 합니다(**본인 책임**: `/system/bin/app_process`를 HMG-API의 래퍼로 바꾸며, HMG-API 제거 시 원래 파일로 복원됨).
4. **NEMESIS 1.17.3**으로 업데이트 → 재시작.
5. **맵 확인**: HMG-API 앱 → Settings → *Check the map on this car* → 재시작. HMG-API 1.1.0은 국내형 260902 맵을 갖고 있지만, 이 확인을 통과해야 훅(모드)이 켜집니다. *Try unchecked maps*와 Home Wi-Fi는 꺼 둡니다.
6. **USB 설치기**: `ev6kr-wireless-carplay-usbap<버전>-mod<버전>-usb.zip`(직접 빌드했다면 `dist/`)을 USB 최상위에 풀고 꽂습니다. "완료" 토스트가 뜰 때까지 기다립니다.
   - usbwifi.hotspot, ev6kr.usbap.sync, 이전 `usb-hotspot-kr`를 지우고, **USB Wi-Fi Hotspot (EV6 KR)**(`ev6kr.usbap`)과 **Wireless CarPlay (EV6 KR, USB Wi-Fi)**(`hmgapi.wireless-carplay-kr`)를 설치합니다. 이미 깔려 있으면 업데이트합니다.
   - NEMESIS가 1.17보다 오래됐거나, HMG-API가 없거나, 다른 무선 카플레이 패키지가 있으면 아무것도 바꾸지 않고 멈춥니다. 결과는 USB의 `CARPLAY-INSTALL-LOG.txt`에 남습니다.
   - 카플레이 모드는 HMG-API에 등록되지 않은 서명 키라 경고가 나오지만 설치는 됩니다.
7. USB를 빼고 **동글을 꽂은 뒤 헤드유닛 재시작**. 드라이버, 기능 플래그, 훅은 재시작 뒤에 적용됩니다. 핫스팟 상태는 NEMESIS 바로가기(화면 위에서 끌어내림)나 NEMESIS 관리자에서 *USB Wi-Fi Hotspot (EV6 KR)*을 Launch 하면 토스트로 나옵니다.
8. **연결**: iPhone에서 예전 핫스팟(`HKG_USB_Hotspot`)과 **`Kia_…` 네트워크를 "이 네트워크 설정 지우기"** 하고, 설정 → 일반 → CarPlay에서 이 차를 지웁니다(손으로 입력한 설정이 남아 있으면 카플레이가 받은 설정과 엇갈립니다). iCloud 키체인을 쓰는 다른 Apple 기기에도 같은 네트워크가 남아 있으면 지웁니다. 이어서 블루투스로 연결하고 카플레이 안내에 따라 진행합니다. **핫스팟 비밀번호를 직접 입력하지 마세요.**
9. **안 되면**: 동글을 빼고 로그 수집 USB(릴리스의 `ev6kr-trylog-usb.zip`, 또는 [usb/trylog/](usb/trylog/))를 꽂아 실행 → 화면에 "EV6KR 로그 수집 완료" 토스트가 뜰 때까지(약 1분) 기다렸다가 빼고 `EV6KR-TRYLOG/` 폴더를 보내주세요. 일찍 빼면 파일이 비어 있습니다(설정 파일은 먼저 적용됨).
   진단 로그(카플레이·iAP2·블루투스·핫스팟 관련 태그 전부 + 그 밖의 경고·오류, 네트워크 샘플)는 기본으로 꺼져 있습니다. 원인을 찾아야 하면 이 USB 루트에 빈 파일 `EV6KR-DEBUG-ON`을 두고 한 번 실행해 켜고, 문제가 생기는 상황을 다시 겪은 뒤 로그를 수집하세요. 켜 두어도 1MB 파일 5개(약 5MB)까지만 남고, `/data` 남은 공간이 100MB보다 적으면 저절로 멈추고 지워집니다. 다 쓰면 `EV6KR-DEBUG-OFF`를 두고 실행해 끕니다(꺼지면 다음 시동 때 진단 파일도 지워짐).

### 차에서 단계별 시험 (0.3.0)

1. **핫스팟만**: 설치 후 재시작 → Launch 토스트가 "핫스팟 켜짐"인지, iPhone의 Wi-Fi 목록에 `Kia_…`가 보이는지 확인 → trylog로 `insmod.log`, `hostapd.log`, `boots`를 확인합니다. 재부팅이 이어지면 보호 장치가 드라이버를 끕니다(Launch 토스트에 "드라이버 꺼짐").
2. **카플레이**: 블루투스로 연결해 무선 카플레이가 열리는지, 길안내·곡 정보·핸들 버튼이 이전처럼 되는지 봅니다.
3. **동글 뽑기·긴 주행**: 정차 상태에서 동글을 뽑았다 꽂아 보고, 그 뒤 30분 넘게 주행하며 끊김이 없는지 봅니다.

### 되돌리기

- **usbwifi.hotspot 구성으로**:
  1. NEMESIS 관리자에서 *USB Wi-Fi Hotspot (EV6 KR)*(`ev6kr.usbap`)을 제거합니다.
  2. Package Store에서 `usbwifi.hotspot`을 설치하고, 릴리스의 `ev6kr.usbap.sync-<버전>-nemesis.zip`으로 동기화 패키지를 설치합니다.
  3. 재시작합니다. 카플레이 모드는 그대로 둡니다(두 구성 모두에서 동작).
- **전부**: 모드(`hmgapi.wireless-carplay-kr`) 제거 → `ev6kr.usbap` 제거 → 필요하면 HMG-API 제거(`app_process` 원본 복원).
- 모드의 변경(기능 플래그 1줄, 권한 파일 1개, 설정값 3개)은 HMG-API 엔진이 원본 그대로 되돌립니다. 라이브러리 패치는 메모리에서만 적용되므로 `/system`의 파일은 바뀌지 않습니다. 드라이버는 재시작하면 내려갑니다.

### 로그

- 핫스팟(`ev6kr.usbap`): `/data/local/ev6kr_usbap/usbap.log`(.old), 서비스 출력 `/data/nemesis/logs/ev6kr.usbap/usbap.log`, `/data/local/tmp/ev6kr_usbap/hostapd.log`·`insmod.log`([hotspot/README.md](hotspot/README.md#파일))
- 이전 구성의 핫스팟 동기화: `/data/nemesis/ev6kr.usbap.sync.log`(256KB를 넘으면 `.old`로 넘김), 진단 logcat `/data/nemesis/ev6kr.usbap.sync.logcat.txt*`(진단 로그를 켰을 때만)
- 모드: `adb logcat -v time -s DiPO:V GPM:V Iap2:V HMG-API:V`(브리지 줄은 `HMG-API: bridge: ...`), 또는 HMG-API 앱의 Car Report
- 이전 구성의 USB 핫스팟: `/data/local/tmp/usbwifi_hotspot/daemon.log`, `hostapd.log`

### 설정

- `ev6kr.usbap`: 동글 설정(`EV6KR-TUNE.txt`, 예: `country=KR`, `channel=`, `txpower=`)은 `/data/local/ev6kr_usbap/usbap.tune`에 들어갑니다. 드라이버 인자는 패키지의 `modules/*.args`입니다.
- 아래 `ev6kr.usbap.sync` 항목은 이전 구성일 때만 해당합니다.
- 동기화 일시 중지: 빈 파일 `/data/nemesis/ev6kr.usbap.sync.disabled` (앱에서 Launch를 누르면 해제되고 즉시 동기화)
- 진단 로그 켜기: 빈 파일 `/data/nemesis/ev6kr.usbap.sync.debug` (로그 수집 USB의 `EV6KR-DEBUG-ON`이 만들고 `EV6KR-DEBUG-OFF`가 지움)
- 순정 카플레이 비밀번호에 영문·숫자 외 문자가 있으면 영문·숫자 12자리로 바꿉니다(iAP2와 같은 `WifiManager` API, 원래 값은 백업 후 제거 시 복원). 그대로 두려면 빈 파일 `/data/nemesis/ev6kr.usbap.sync.keeppsk`
- USB 핫스팟이 STA(클라이언트) 모드일 때는 동기화하지 않습니다.
- 차 LTE 공유: 0.1.12부터 끕니다(순정처럼 iPhone은 자기 셀룰러 사용). 다시 켜려면 `/data/nemesis/ev6kr.usbap.sync.tune`에 `lte_share=1`(trylog USB의 `EV6KR-TUNE.txt`로도 설정)
- 모드 설정(HMG-API 앱): 길안내(tbt), 블루투스 브리지(bridge), 무선 오디오(audio), 무선 카플레이 곡 정보(now_playing, 0.1.13, 기본 켬, 재시작 후 적용: 계기판·미디어 위젯·분할 화면의 곡 제목), 블루투스 준비 즉시 카플레이 시작(early_start, 0.1.12, 기본 켬, 재시작 후 적용), USB 메모리·허브가 유선 안드로이드 오토를 시작하지 않게(usb_drives).
  0.2.1에서 추가(모두 기본 켬, 재시작 후 적용): 계기판 곡 팝업에 아티스트(cluster_artist), 무선 통화 상태(call_state), 통화가 없을 때 통화 버튼으로 카플레이 전화(call_key_phone, call_state 필요; 0.2.9부터 통화 상태를 받기 전에도 동작), 음성 버튼 짧게 눌러도 시리(siri_key), 시동을 끌 때 카플레이 음악을 마지막 소리로 유지(audio_resume).
  0.2.8에서 추가(기본 켬, 재시작 후 적용): 교차로 근처에서 카플레이 회전을 순정 내비 형식으로(tbt_standard, AR HUD 화살표). 계기판·HUD 방향 표시가 이상하면 끄면 이전처럼 아이콘만 보냅니다.
  0.3.1에서 추가(기본 켬, 재시작 후 적용): 시동 뒤 첫 무선 연결 때 카플레이 지도 화면(auto_maps). 시동 직후 안내 화면, 카메라 화면, 화면 꺼짐 중에는 최대 2분 기다립니다. 주행 중 다시 연결될 때는 화면을 바꾸지 않습니다.
  ★ 버튼(차량 설정의 버튼 설정): "Apple CarPlay"(카플레이 열기), "Apple CarPlay 지도"(0.2.3, 카플레이 지도 화면으로 바로)

## 빌드

```sh
tools/build.sh keygen     # 처음 한 번: 모드 서명 키 ~/hmg-private/keys/ev6kr-mods.key (저장소 밖, 백업 필수)
driver/build.sh <차량 /proc/config.gz> # 동글 드라이버 둘 (Docker): build/driver/
tools/build.sh            # dist/: ev6kr.usbap, 카플레이 모드, USB 설치기, 이전 구성(sync 패키지·묶음), 점검·로그 USB
tools/build.sh release    # 릴리스용 파일: dist/release/ (SHA256SUMS.txt 포함)
sh tests/hotspot-test.sh  # ev6kr.usbap 서비스 시험 (MOCK_SH=mksh 로 차량과 같은 셸 사용 가능)
sh tests/install-test.sh  # USB 설치기 시험 (STICK_SH=mksh)
sh tests/apsync-test.sh   # 이전 구성의 동기화 패키지 시험
sh tests/nowplaying-test.sh; sh tests/clustertext-test.sh; sh tests/carturns-test.sh  # 카플레이 모드 시험 (JDK)
```

필요: JDK(javac/java), Android SDK(`platforms/android-*/android.jar`, build-tools `d8`), python3, zip, rsvg-convert, 그리고 옆 폴더의 HMG-API 클론(`../HMG-API`). 빌드는 그 클론에서 `v1.1.0` 태그(`HMGAPI_TAG`)를 `build/hmgapi-v1.1.0/`으로 꺼내 읽기만 합니다. 소스 폴더를 직접 주려면 `HMGAPI_DIR`.
**서명 키는 잃어버리면 같은 모드의 업데이트를 만들 수 없습니다**(차에 설치된 모드가 키에 묶임).

## 알려진 제약과 미확인 사항

- **차량 확인 범위**: 한 대(국내형 EV6, 260902)에서만 확인했습니다. 확인 항목은 맨 위 상태를 보세요. 다른 차종은 [차량 정보 수집 안내](docs/CARINFO.md)를 보세요.
- **동글**: 정상 동작을 확인한 동글은 ipTIME AX900UA·AX900MINI(RTL8831BU, `8851bu` 드라이버)와 ipTIME A3000mini(RTL8812BU, `88x2bu` 드라이버)입니다([49절](docs/ANALYSIS.md)). A3000mini는 짧은 세션(162초, 103초)으로 확인했고, 긴 주행은 아직 시험하지 않았습니다. 다른 RTL8812BU 동글 한 개는 송신 체인 불량으로 링크가 무너졌고, 송신 경로·전력·1T2R 같은 소프트웨어 조정으로도 해결되지 않았습니다([29절](docs/ANALYSIS.md)). A3000mini는 같은 칩으로 송신 실패 0%였으므로, 그 동글 개체의 하드웨어 문제로 봅니다. 5GHz를 지원하지 않는 동글(예: 2.4GHz 전용 AX300급)은 쓸 수 없습니다.
- **길안내**: 내비 앱이 iAP2 길안내 정보를 보내야 클러스터·HUD에 표시됩니다. T맵과 네이버지도는 확인했습니다. 네이버지도는 앱의 CarPlay 설정(톱니바퀴 → 네비게이션 탭)에서 HUD 스위치를 켜야 보냅니다. 다른 앱은 시험하지 않았습니다.
- **usbwifi.hotspot 자동 업데이트**(이전 구성): `AUTO_UPDATE=1`(기본)이면 LTE로 GitHub에서 스스로 업데이트합니다. 업데이트 중 핫스팟이 몇 분간 반복해서 다시 만들어진 적이 있습니다([26절](docs/ANALYSIS.md)).
- **USB 포트**: 이 차는 데이터 USB 포트가 하나라서, 동글을 꽂아 두면 유선 카플레이·USB 메모리는 허브 없이 쓸 수 없습니다.
- **DiPO의 USB 리셋**: DiPO는 카플레이 세션이 약 6초 안에 열리지 않으면 USB 포트 전원을 껐다 켭니다(유선용 복구). 모드가 동글이 꽂혀 있는 동안(Realtek USB 드라이버에 USB 인터페이스가 묶여 있을 때) DiPO 프로세스에서 이 리셋을 막고, 막든 안 막든 HMG-API 로그에 `USB power reset …`을 남깁니다.
- **USB 핫스팟 복구**(이전 구성): `usbwifi.hotspot` 데몬은 USB 버스 리셋이나 빠른 재연결을 알아채지 못해 핫스팟을 다시 띄우지 않습니다(사라진 `rtwlan0`에 주소가 남고 새 `rtwlanN`은 미설정). 동기화 서비스가 이 상태를 약 1분 30초 뒤 감지해 재시작을 요청합니다. 근본적으로는 USB 패키지 쪽 수정이 필요합니다.
- **카플레이 IE**: 순정은 핫스팟 비콘용 카플레이 정보 요소를 설정에 저장하지만 순정 핫스팟 시작 경로에서 쓰이는 곳은 찾지 못했고, USB 핫스팟에도 넣지 않았습니다. 넣지 않아도 iPhone은 iAP2로 받은 SSID·비밀번호로 접속합니다(iAP2는 채널을 보내지 않으므로 iPhone이 SSID로 찾아갑니다).
- **핸들 버튼·음악 자동 재생(0.2.1)**: DiPO의 난독화된 메서드를 이름과 시그니처로 찾습니다. 펌웨어가 바뀌어 찾지 못하면 그 기능만 꺼지고 HMG-API 로그에 남습니다. 시동을 다시 켰을 때 음악이 이어지는 부분(audio_resume)과 아이폰 두 대일 때의 동작(0.2.3)은 차에서 아직 확인하지 못했습니다. 아이폰이 블루투스로 통신하는 동안(통화 상태를 받기 전)에는 통화 중에 통화 버튼을 누르면 끊기지 않고 보류가 됩니다(순정과 같음, [48절](docs/ANALYSIS.md)).
- **AR HUD 화살표(0.2.8)**: 교차로 약 457 m 안에서만 순정 형식으로 보내고, 그보다 멀 때와 HUD의 다음 회전 목록은 아이콘입니다. 계기판의 채워지는 거리 막대는 제한속도와 같은 프레임이라 비워 둡니다(HMG-API에 연결 지점이 더 필요). T맵의 회전교차로는 회전 종류 없이(0) 와서 지금도 표시되지 않습니다. 갈림길·고속도로 출구·회전교차로·도착은 차에서 아직 확인하지 못했습니다([47절](docs/ANALYSIS.md)).
- **HUD 그림 칸**: HUD는 음원 종류마다 곡 정보 옆에 그림을 그리는데, 카플레이용 그림은 없어 비어 있습니다. 카플레이를 다른 음원으로 알리면 계기판 팝업과 HUD 곡 정보가 아예 표시되지 않아(0.2.5 시험) 순정 그대로 둡니다. 계기판·HUD로 앨범아트 이미지를 보내는 순정 경로는 없습니다([46절](docs/ANALYSIS.md)).
- **무선 안드로이드 오토**: 켜지 않았습니다(카플레이 무선 플래그만). 안드로이드 오토 길안내 네이티브 패치는 국내형 라이브러리가 달라 적용되지 않습니다.
- **HMG-API 차량 탐색기**: 국내형 BtSettings에서 `btsettings.projection_helper`를 엉뚱한 클래스로 잡아 그 지점들이 빠집니다(Mac의 `map-car.py`는 찾음). 모드의 지점이 하나라도 빠지면 모드 훅 전체가 꺼지므로, 이 지점을 쓰는 미국·캐나다 전용 메뉴 기능을 뺐습니다.
- **HMG-API 코어**: 1.1.0에는 국내형 EV6 260902 맵이 들어 있습니다("probed": 차의 파일에서 만든 맵). 이 차에서 *Check the map on this car*를 통과해야 훅이 켜집니다. `app_process` 빌드 확인이 필요합니다. 1.1.0은 모드 앱과 HMG-API 서비스의 휴대폰망(`rmnet+`) 사용을 막지만, 카플레이 모드는 휴대폰망을 쓰지 않습니다.
- **USB 대시보드와의 관계**(이전 구성): 대시보드에서 AP SSID·비밀번호를 바꾸면 30초 안에 순정 카플레이 값으로 되돌아갑니다(카플레이가 그 값을 iPhone에 주기 때문). 대시보드는 설정값을 따옴표 없이 저장하므로, 순정 비밀번호에 특수문자가 있으면 대시보드 화면에는 따옴표가 붙어 보일 수 있습니다(데몬은 정확히 읽음).
- **셸**: 스크립트는 sh·dash·mksh로 시험합니다(차량은 mksh).
- **자체 드라이버 구성(0.3.0부터)**: `ev6kr.usbap` 0.1.2와 AX900MINI로 핫스팟, 카플레이, 동글 뽑기를 차에서 확인했습니다(2026-12-13). 긴 주행, AX900UA, A3000mini(`88x2bu`)는 아직입니다([hotspot/README.md](hotspot/README.md)). 드라이버 때문에 재부팅이 이어지면 보호 장치가 드라이버를 끄고, usbwifi.hotspot 구성으로 되돌릴 수 있습니다.

## 면책

- **비공식 프로젝트입니다.** 현대자동차·기아·현대모비스·Telechips·Apple 등 어떤 제조사의 승인이나 지원도 받지 않았습니다. 상표는 각 소유자의 것입니다.
- **보증하지 않습니다.** 소프트웨어는 "있는 그대로" 제공되며, 법이 허용하는 범위에서 어떤 명시적·묵시적 보증도 하지 않습니다(AGPL-3.0 제15·16조).
- **결과는 설치한 사람이 책임집니다.** 다음을 포함한 모든 손해의 책임은 사용자에게 있습니다.
  - 헤드유닛 부팅 불가나 고장. 복구에 서비스센터 입고가 필요할 수 있습니다.
  - 블루투스 통화, 내비게이션, 카메라 화면 등 순정 기능의 오작동
  - 펌웨어 업데이트 뒤 동작 중단이나 충돌, 설정·데이터 손실
  - 제조사·판매점의 보증이나 무상수리 거부
- **이 저장소가 하지 않는 일:** 차량 CAN 메시지를 직접 보내지 않고, MICOM·부트로더·모뎀 펌웨어를 바꾸지 않습니다. 이것이 안전을 보장한다는 뜻은 아닙니다.
- **전파 관련:** USB 무선랜 동글은 국내 전파 인증(KC)을 받은 제품을 쓰세요. 송신 경로·전력 조정 기능은 시험용이며, 인증 범위를 벗어나는 설정은 사용자 책임입니다.
- **운전 중에는 조작하지 마세요.** 설치·설정·로그 수집은 정차 상태에서 하고, 카플레이는 도로교통법에 맞게 사용하세요.
- **개인정보:** [usb/trylog/](usb/trylog/) 수집본에는 휴대폰 이름, 블루투스·Wi-Fi 주소, 헤드유닛 정보가 들어갈 수 있습니다. 공개 이슈에 그대로 올리지 마세요.

## 라이선스

AGPL-3.0 ([LICENSE](LICENSE)). 의존 프로젝트의 라이선스는 [의존 프로젝트와 제약](#의존-프로젝트와-제약)에 있습니다. HMG-API의 코드를 바탕으로 하며, 출처는 [NOTICE.md](NOTICE.md)에 있습니다. [driver/](driver/)와 `ev6kr.usbap`에 들어가는 드라이버(`.ko`)는 GPL-2.0입니다.
제조사 앱·라이브러리는 포함하지 않습니다(해시 기반 레시피, md5 목록, 훅 이름만).
