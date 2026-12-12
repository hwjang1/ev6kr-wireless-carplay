# ev6kr.usbap: USB Wi-Fi 핫스팟 (자체 드라이버)

국내형 EV6(Wi-Fi 칩 없음)에서 무선 카플레이가 접속할 핫스팟을 USB Wi-Fi 동글로 띄우는 **NEMESIS 패키지**입니다.
드라이버는 이 저장소에서 직접 빌드합니다([driver/](../driver/)).
**usbwifi.hotspot, ev6kr.usbap.sync, HMG-API 모두 필요 없습니다.** 카플레이 모드는 따로 HMG-API로 설치합니다.

- NEMESIS **1.17 이상**이 필요합니다(패키지 형식 1.2, 아이콘).
- usbwifi.hotspot·ev6kr.usbap.sync와는 함께 설치되지 않습니다(`depends="!…"`).
- 이전 HMG-API 모드 `usb-hotspot-kr`가 남아 있으면 설치를 거부합니다.
- 바꿔 설치하는 일은 USB 설치기([usb/install/](../usb/install/))가 합니다.

| | usbwifi.hotspot + ev6kr.usbap.sync (이전) | ev6kr.usbap (지금) |
|---|---|---|
| 드라이버 | usbwifi.hotspot의 빌드 | 이 저장소의 빌드: `8851bu`(RTL8851BU/8831BU: ipTIME AX900UA·AX900MINI), `88x2bu`(RTL8812BU/8822BU: ipTIME A3000mini) |
| SSID·비밀번호 | apsync가 usbwifi.hotspot 설정 파일을 고치고 재시작시킴 | `softap.conf`에서 바로 hostapd로 |
| DHCP | dnsmasq를 1067번 포트로 띄우고 드라이버가 변환 | dnsmasq를 67번 포트로. 게이트웨이·DNS가 없어 iPhone은 자기 모바일 데이터를 계속 씀 |
| 인터넷 공유(LTE NAT) | 켜짐 | 없음 (카플레이에 불필요) |
| 자동 업데이트 | GitHub에서 스스로 업데이트 | 없음 |
| 진단·튜닝 | apsync | 같은 코드([shared/rtwlan.sh](../shared/rtwlan.sh)) |

## 동작
- **서비스 시작**: NEMESIS가 부팅할 때(그리고 설치 직후) root 서비스 `usbap`을 띄우고, 죽으면 다시 띄웁니다.
- **드라이버 먼저 올림**: 서비스는 시작하자마자 들어 있는 드라이버를 모두 올립니다. 동글이 나타나는 순간 드라이버가 잡아야 하기 때문입니다. 늦게 올리면 헤드유닛의 프로젝션 스택이 AOA 요청으로 동글을 먼저 건드려 `Chip id is undefined`로 동글이 시작되지 않습니다.
  - 드라이버별 인자는 `modules/<드라이버>_<플랫폼>.args`에 있습니다([driver/modules.txt](../driver/modules.txt)). 전원 절약을 끄고, 인터페이스 이름을 `rtwlan%d`로 둡니다.
- **CD 꺼내기**: 처음에 CD-ROM으로 잡히는 동글(AX900UA)은 SCSI 명령으로 CD를 꺼내 무선랜으로 바꿉니다.
- **3초마다 확인하는 것**:
  1. usbwifi.hotspot이나 `usb-hotspot-kr`가 있으면 아무것도 하지 않습니다(같은 동글을 두고 다투지 않도록).
  2. 꽂힌 동글이 어느 드라이버 것인지 `modules/*.ids`로 찾고, 그 드라이버가 동글을 잡았는지 봅니다.
     - 이미 다른 빌드의 같은 드라이버가 올라와 있으면(srcversion이 다르면) 그대로 두고 재부팅을 안내합니다. usbwifi.hotspot에서 바꾼 직후가 이 경우입니다.
     - 드라이버가 올라가지 않으면 그 부팅에서는 다시 시도하지 않습니다.
     - 동글이 꽂혔는데 드라이버가 잡지 못하면 약 12초 뒤 한 번 다시 붙입니다. 그래도 안 되면 "동글을 다시 꽂으라"고 로그에 남깁니다.
  3. 순정 카플레이 핫스팟 설정을 읽어 hostapd를 띄웁니다. 설정은 `/data/misc/wifi/softap.conf`의 ConnectivitySSID/PSK와 채널이고, hostapd 설정은 `/data/local/tmp/ev6kr_usbap/hostapd.conf`(root만 읽기 가능)에 씁니다.
     - 국가 코드는 `country_code=KR`입니다. 동글이 채널을 못 잡던 문제("Could not set channel for kernel driver") 대비이고, `EV6KR-TUNE.txt`의 `country=`로 바꿀 수 있습니다.
     - 주소는 `rtwlanN`에 `192.168.43.1/24`입니다. Android 정책 라우팅 테이블(`ip rule`의 60, 61 등)에도 이 서브넷 경로를 넣습니다.
  4. dnsmasq로 DHCP를 띄웁니다(`192.168.43.10-100`).
  5. 동글을 빼면 hostapd와 dnsmasq를 끕니다. 다시 꽂거나, hostapd가 죽거나, 설정·채널이 바뀌면 다시 띄웁니다.
- **A-MPDU**: iPhone의 A-MPDU(block ack)는 받지 않습니다(88x2bu). 드라이버가 처음부터 거부하고, hostapd를 띄우기 전에도 한 번 더 적용합니다. 받으면 v5.13.1 드라이버가 헤드유닛을 재부팅시켰습니다(8차 시험).
- **진단·튜닝**: apsync와 같습니다. 수신 backlog, netsample, 디버그 logcat, 송신 경로 순환 비교(`txpath=cycle`, 기본은 꺼짐), 송신 전력(`txpower`), 채널(`channel`).
- **서비스가 멈출 때**(패키지 제거): hostapd·dnsmasq를 끄고 backlog·송신 경로·전력을 되돌립니다. 드라이버는 재부팅할 때까지 남습니다.

## 재부팅 보호
드라이버가 이 차에서 처음 쓰는 빌드라서, 드라이버 때문에 재부팅이 반복되면 스스로 멈춥니다.
- **조건**: 드라이버를 올린 부팅이 3분 안에 끝나고 바로(2분 안에) 다음 부팅이 시작되는 일이 **두 번 이어지면**, 드라이버를 꺼 둡니다(`/data/local/ev6kr_usbap/drivers.off`). 핫스팟은 뜨지 않고, 카플레이는 유선만 됩니다.
- **다시 켜기**: NEMESIS 바로가기나 NEMESIS 관리자에서 이 패키지를 **Launch** 하면 됩니다. 다음 부팅부터 다시 올립니다.
- **평소 Launch**: 지금 상태 한 줄(동글, 드라이버, 채널, 접속한 기기 수)이 토스트로 뜹니다.
- **HMG-API 쪽 보호 장치**: HMG-API 1.1.0도 빠른 재시작이 이어지면 훅을 끕니다(연속 6번, 또는 한 부팅 안에서 3번). 이 서비스는 그 상태를 로그에 남깁니다. trylog 스틱에 `EV6KR-HOOKS-RESET`을 두고 실행하면 초기화됩니다.

## 파일
| 위치 | 내용 |
|---|---|
| `/data/nemesis/apps/ev6kr.usbap/` | 패키지: `modules/`(드라이버 `.ko`, `.ids`, `.srcversion`, `.args`, `.usb`, 패치, `SOURCE.txt`), `scripts/`, `svc/`, `bin/` |
| `/data/local/ev6kr_usbap/` | 업데이트해도 남는 것: `usbap.log`(.old), `state`, `boots`, `drivers.off`, `usbap.tune`, `usbap.netsample.txt`, `usbap.logcat.txt*`, `usbap.debug`, `driver-start.log`·`driver-retry.log`(동글을 드라이버가 시작하지 못했을 때 그 시점의 드라이버 커널 로그) |
| `/data/nemesis/logs/ev6kr.usbap/usbap.log` | 서비스 출력 (NEMESIS가 보관) |
| `/data/local/tmp/ev6kr_usbap/` | `hostapd.conf`(600), `hostapd.pid`, `hostapd.log`, `iface`, `insmod.log`, `dhcp/`(dnsmasq 로그·임대) |

trylog 스틱(16판)이 이 파일들과 커널 설정, `ip rule`, `iptables -S`를 모읍니다. 핫스팟 비밀번호는 가립니다.
`EV6KR-TUNE.txt`와 `EV6KR-DEBUG-ON/OFF`도 이 패키지가 있으면 이 패키지 파일에 적용됩니다. 디버그 기록(logcat 파일, netsample)은 기본으로 꺼져 있습니다.

## 방화벽
HMG-API 모드가 아니라서 HMG-API의 방화벽 규칙은 이 서비스와 상관없습니다. HMG-API 1.1.0이 휴대폰망(`rmnet+`)을 막는 대상은 모드 앱과 HMG-API 서비스뿐입니다.
지금까지 본 순정 방화벽은 기본 정책이 ACCEPT이고 `rtwlan` 규칙이 없었습니다. 그래서 서비스는 규칙을 넣지 않고, 시작할 때 `iptables -S`의 정책과 `rtwlan` 줄만 로그에 남깁니다.

## 설치와 되돌리기
- 설치: [usb/install/](../usb/install/)의 USB 설치기가 usbwifi.hotspot과 ev6kr.usbap.sync를 지우고, 이 패키지와 카플레이 모드를 설치합니다. 설치 뒤 재시작합니다.
- 되돌리기(usbwifi.hotspot으로):
  1. NEMESIS 관리자에서 이 패키지를 제거합니다.
  2. Package Store에서 usbwifi.hotspot을, 릴리스의 `ev6kr.usbap.sync-<버전>-nemesis.zip`으로 동기화 패키지를 설치합니다.
  3. 재시작합니다.
  4. 카플레이 모드는 두 구성 모두에서 동작합니다.

## 동글 뽑기 주의
이전 88x2bu 빌드로 핫스팟이 떠 있을 때 동글을 뽑자 헤드유닛이 재부팅된 적이 있습니다(9차 수집). 그 뒤 두 드라이버 모두 뽑힘 처리를 고쳤습니다. 0.1.2의 `8851bu`로는 핫스팟과 카플레이가 떠 있을 때 뽑아도 재부팅되지 않았습니다(2026-12-13, ANALYSIS 53절). `88x2bu`(A3000mini)로는 아직 확인하지 않았습니다. 로그 스틱으로 바꿀 때는 차를 끄고 헤드유닛이 꺼진 뒤 바꾸는 편이 여전히 안전합니다.

## 차량에서 확인한 것 (0.1.2, 2026-12-13, AX900MINI)
- 0.1.0·0.1.1은 AX900MINI의 칩 시작에 실패했습니다. 원인은 빌드용 커널 준비였습니다. 차량의 64비트 `dma_addr_t`가 빠져 `struct urb` 모양이 달랐습니다(ANALYSIS 51·52절). 0.1.2의 두 드라이버는 차량 설정 심볼을 유지해 다시 빌드했습니다(`driver/README.md`).
- 0.1.2: 부팅 10초에 `rtwlan0`, 19초쯤 핫스팟(5 GHz 149번, `country_code=KR`), iPhone 접속과 DHCP(순정 dnsmasq, 67번 포트), 부팅 36초쯤 무선 카플레이 세션.
- 핫스팟이 떠 있을 때 동글을 뽑아도 헤드유닛은 계속 동작했습니다. 드라이버 경고 두 개는 ANALYSIS 53절에 있습니다.

## 차량에서 아직 확인하지 않은 것
- 긴 주행, AX900UA(CD-ROM 단계가 있는 동글), A3000mini(`88x2bu`)
