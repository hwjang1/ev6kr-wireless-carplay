# USB Wi-Fi 동글 드라이버 (RTL8812BU / RTL8822BU, RTL8851BU / RTL8831BU)

NEMESIS 패키지 `ev6kr.usbap`([hotspot/](../hotspot/))이 쓰는 드라이버입니다. 이 폴더의 파일은 **GPL-2.0**입니다(Realtek 드라이버의 수정분이기 때문). 저장소의 나머지는 AGPL-3.0입니다.

- 원본 (둘 다 GPL-2.0):
  - `88x2bu` (RTL8812BU / RTL8822BU): [morrownr/88x2bu-20210702](https://github.com/morrownr/88x2bu-20210702) @ `418d71cc` (Realtek v5.13.1)
  - `8851bu` (RTL8851BU / RTL8831BU): [fofajardo/rtl8851bu](https://github.com/fofajardo/rtl8851bu) @ `9e37e7a1` (Realtek v1.19.10)
- 대상: 헤드유닛 커널 `3.18.24-tcc` (`vermagic 3.18.24-tcc SMP preempt mod_unload ARMv7 p2v8`), AOSP `arm-eabi-4.7`
- 수정: [patch-88x2bu.py](patch-88x2bu.py), [patch-8851bu.py](patch-8851bu.py). usbwifi.hotspot(HKG_5W_USB_Wlan)의 코드는 쓰지 않고 새로 작성했습니다.

## 빌드

```sh
driver/build.sh <차량 커널 설정> [tcc803x|tcc897x] [88x2bu|8851bu|all]
```

- **커널 설정**은 차량의 `/proc/config.gz`입니다. trylog 스틱(4판부터)이 `EV6KR-TRYLOG/kernel-config.gz`로 저장하며, `.gz` 그대로 넘겨도 됩니다.
- 드라이버를 지정하지 않으면 둘 다 빌드합니다. `REV=<커밋>`(다른 원본 커밋)은 드라이버를 하나 지정했을 때만 씁니다.
- Docker(linux/amd64)가 필요합니다.
- 툴체인(AOSP kitkat-release `arm-eabi-4.7`), 커널 소스(kernel.org 3.18.24), 드라이버 소스는 처음 한 번만 받아서 `ev6kr-kbuild` 볼륨에 보관합니다.
  - 이미 받아 둔 볼륨이 있으면 `KBUILD_SEED_VOLUME=<볼륨>`으로 복사해 씁니다. 그 볼륨에 `arm-eabi-4.7/`과 `src/linux-3.18.24/`가 있어야 합니다.
- 결과물은 `build/driver/`에 생깁니다.
  - `<드라이버>_<platform>.ko`
  - `.ids`: 이 드라이버가 받는 USB vendor:product. 서비스는 이 목록에 있는 동글이 꽂혔을 때만 드라이버를 올립니다.
  - `.srcversion`: 같은 이름의 다른 드라이버(usbwifi.hotspot의 것)와 구별할 때 씁니다.
  - `.info`: vermagic, sha256
  - `.rev`: 빌드한 원본 커밋
- 컴파일 경고 전체는 볼륨의 `work-…/build.log`에 남습니다.
- `tools/build.sh usbap`이 이 결과물을 패키지의 `modules/`에 넣습니다. 드라이버마다 모듈 인자(`.args`)와 USB 드라이버 이름(`.usb`)은 [modules.txt](modules.txt)에서 옵니다.

### 커널 준비: 차량 설정의 심볼 유지 (carconfig.py)

차량 커널은 Telechips의 3.18.24이고, 빌드는 kernel.org의 3.18.24로 합니다.
- **문제:** Telechips의 Kconfig는 kernel.org의 ARM 멀티플랫폼 빌드가 켜지 않는 심볼을 켭니다. 그래서 차량 설정을 그대로 넣어도 `olddefconfig`가 그 심볼을 지웠습니다. 그 가운데 몇 개는 모듈이 직접 채우는 커널 구조체의 모양을 바꿉니다.
  - `CONFIG_ARCH_DMA_ADDR_T_64BIT`(64비트 `dma_addr_t`): `struct urb`의 `complete`가 120에서 132로, 크기가 124에서 136으로 바뀝니다. 이 심볼 없이 빌드한 모듈은 `usb_fill_bulk_urb()`가 완료 함수를 커널이 보지 않는 자리에 씁니다. 그러면 `usb_submit_urb()`가 모든 bulk 전송을 곧바로 거부합니다.
    - 2026-12-12 차량 로그: 8851bu의 펌웨어 내려받기 첫 USB 송신(`__fwhdr_download: PLTFM_TX fail`)
    - 이전 88x2bu 자체 빌드도 같은 원인이었을 것입니다(ANALYSIS 21절의 `Could not set channel for kernel driver`).
  - `CONFIG_PINCTRL`: `struct device`에 필드가 생겨 `devt`가 4바이트 뒤로 갑니다. 1번(usbfs 차단) 수정은 `devt`에 씁니다.
  - `CONFIG_ZONE_DMA`: 메모리 영역 수가 달라집니다(`bounds.h`, 페이지 플래그).
- **해결:** `carconfig.py`가 차량 설정에서 `=y`인 심볼 가운데 kernel.org Kconfig에도 있는 것을 Kconfig 조각(`arch/arm/Kconfig.ev6kr-car`, `default y`)으로 만듭니다. `inside.sh`가 이 조각을 `arch/arm/Kconfig`에서 읽게 합니다.
  - 그래서 `autoconf.h`, `bounds.h`, `asm-offsets.h`를 kbuild가 한 설정에서 만듭니다.
  - Telechips 트리에만 있는 심볼은 kernel.org 헤더가 보지 않으므로 넣지 않습니다.
  - `CONFIG_NEED_MACH_IO_H`는 뺍니다. Telechips 머신 폴더의 `<mach/io.h>`가 필요하고, 포트 I/O 매크로만 바꿉니다.
- **결과(tcc803x):** 차량의 `=y` 1,046개 중 889개를 유지합니다. 안 되는 5개는 선택지 항목이나 `def_bool n` 심볼이고 구조체와 관계없습니다.
  - `FB_CFB_*` 3개, `DEBUG_UART_PL01X`
  - `USB_PHY`: 함수 스텁만 바꿈
- **확인:** 새 8851bu의 `rtw_usb_write_port`는 `complete`/`context`를 132/128에 씁니다. 이전 빌드는 120/116에 썼습니다.
- **표시:** 이렇게 빌드한 모듈에는 `ev6kr_kernel=car-config`가 있습니다(modinfo). 이 한 줄 때문에 srcversion도 이전 빌드와 다릅니다.
  - 8851bu `687CF491320186364C80B7A`, 88x2bu `09855404C6D07FDBA65C0F1`
- 준비 방식이 바뀌면(`PREP`) 객체 폴더를 지우고 다시 준비합니다. 차량 설정에 64비트 `dma_addr_t`가 있는데 준비된 커널에 없으면 빌드를 멈춥니다.
- 남는 한계: Telechips가 자기 심볼 아래에서 kernel.org 헤더의 구조체를 바꿨다면 알 수 없습니다. usbwifi.hotspot의 드라이버(같은 kernel.org 3.18.24 + 차량 설정)가 차에서 동작했으므로 그런 차이는 없는 것으로 봅니다.

## 88x2bu: 수정 내용 (patch-88x2bu.py)

1. **usbfs가 동글을 열지 못하게 함.** 헤드유닛의 프로젝션 스택은 모든 USB 장치를 열어 Android 액세서리(AOA) 모드를 요청합니다. 드라이버가 동글을 잡고 있는 동안에는 장치 번호에 표시 비트(`0x00080000`)를 더합니다. 그러면 `/dev/bus/usb` 노드와 맞지 않아 `usbdev_open()`이 장치를 찾지 못합니다. 동글을 뺄 때와 probe가 실패할 때는 원래대로 돌립니다.
2. **뽑힌 동글은 해제 전에 "사라짐"으로 표시.** 원본은 넷디바이스를 먼저 해제하고 나중에 표시합니다. 그래서 해제 과정(hostapd의 stop_ap 등)이 이미 없는 장치에 USB 입출력을 시도합니다.
3. **ethtool 드라이버 정보의 NULL 가드.** v5.13.1에 새로 생긴 함수가 부모 장치를 그대로 따라갑니다. Android netd가 보내는 `ETHTOOL_GDRVINFO`에서 패닉이 날 수 있는 경로를 막았습니다.
4. **빌드 옵션.** `/proc` 진단 항목을 켭니다(샘플러와 송신 경로·전력 조정에 필요). PHY 파라미터는 내장하고, 송신 전력은 efuse의 속도별 값을 쓰며, 오류·경고는 dmesg에 남깁니다.
5. **RX A-MPDU 처음부터 거부.** iPhone의 block ack 세션을 받으면 이 드라이버가 카플레이 트래픽 시작 몇 초 만에 헤드유닛을 재부팅시켰습니다(8차 시험). `/proc/net/rtl88x2bu/<if>/rx_ampdu`에 255를 쓰면 실험용으로 다시 켤 수 있습니다.

인터페이스 이름(`rtwlan%d`), 절전 끄기, NAPI/GRO 끄기는 패치하지 않고 모듈 인자로 넘깁니다.

### usbwifi.hotspot 빌드와 다른 점 (차량 시험 전)
- **넷디바이스를 정상적으로 등록하고 해제합니다.** usbwifi.hotspot은 핫언플러그 때문에 부모 장치 연결을 빼고 해제하지 않았습니다(재연결 때 `rtwlan1`, `rtwlan2`… 로 늘어나던 원인). 이 빌드에서는 다시 꽂아도 `rtwlan0`으로 돌아옵니다. 8차 시험에서 동글을 뺄 때 커널은 버텼습니다(동글이 시작되지 않은 상태였음). 핫스팟이 떠 있을 때 빼는 경우는 아직 확인하지 못했습니다. 패닉이 나도 재부팅 뒤에는 동글이 없으면 드라이버가 잡을 장치가 없으므로 그대로 복구됩니다.
- **DHCP 67↔1067 포트 변환이 없습니다.** dnsmasq가 67번 포트를 그대로 씁니다.

## 8851bu: RTL8851BU / RTL8831BU (0.1.2, AX900MINI로 차량 확인)

ipTIME AX900UA, AX900MINI(`0bda:b831`, "RTL8831BU")용입니다. AX900UA가 처음에 CD-ROM(`0bda:1a2b`)으로 보이는 것은 드라이버가 아니라 서비스가 처리합니다.

- 원본: fofajardo/rtl8851bu @ `9e37e7a1101316a05d5daede91549ea779b64539` (2026-09-07, Realtek v1.19.10-78-gfbe3fba11.20240422 기반)
- 모듈 버전: `v1.19.10-78-gfbe3fba11.20240422`. `.ko` 안에 빌드 시각이 들어가므로 sha256은 빌드할 때마다 바뀝니다(srcversion은 그대로).

### 수정 내용 (patch-8851bu.py)

1. **usbfs가 동글을 열지 못하게 함.** 88x2bu 1번과 같습니다. probe 맨 처음에 표시 비트를 더하고, disconnect에서 USB 코어가 노드를 지우기 전과 probe가 실패할 때 원래대로 돌립니다.
2. **뽑힌 동글은 해제 전에 "사라짐"으로 표시.** 원본도 넷디바이스를 먼저 해제하고 나중에 표시합니다. 장치 상태가 `USB_STATE_NOTATTACHED`(뽑힘, rmmod 아님)이면 해제 전에 `dev_set_surprise_removed()`를 부릅니다. 이 함수는 PHL 계층에도 알립니다(명령 디스패처 정지, HAL에 `MSG_EVT_SURPRISE_REMOVE`).
3. **NULL 가드.**
   - ethtool 드라이버 정보: 88x2bu 3번과 같은 모양입니다. 원본은 `bus_info`를 채울 때 `wdev`도 확인하지 않습니다.
   - 송신 경로의 station 찾기(`rtw_get_primary_stainfo_by_addr`): 주소에 해당하는 station이 없으면 초기화되지 않은 포인터를 따라갔습니다. 핫스팟을 막 떠난 폰에게 가는 패킷이 이 경우입니다. 호출하는 쪽은 NULL을 받아 패킷을 버리도록 되어 있어서 NULL을 돌려주게 했습니다.
4. **빌드 옵션.**
   - PHY 파라미터와 efuse는 내장된 것만 씁니다(유닛의 파일을 읽지 않음). 펌웨어도 원본대로 내장입니다.
   - 오류·경고를 dmesg에 남깁니다(`CONFIG_RTW_DEBUG=y`, 로그 수준 3).
   - `/proc` 진단 항목은 원본대로 켜져 있습니다.
   - 플랫폼은 x86 PC 대신 일반 little-endian ARM + cfg80211입니다(`platform/gen5w.mk`).
   - 동시 모드(`CONFIG_CONCURRENT_MODE`)를 꺼서 동글 하나에 넷디바이스가 하나입니다.
   - kbuild로 빌드할 때 `platform/*.mk`를 커널 쪽 폴더에서 찾던 경로를 고쳤습니다.
   - 같은 컴파일 플래그가 두 번씩 넘어가던 것을 한 번으로 줄였습니다. 컴파일 명령이 4,095자를 넘으면 modpost가 그 소스를 srcversion에 넣지 않습니다. 그래서 srcversion이 소스와 상관없는 값(`533BB7E5866E52F63B9ACCB`)이었고, 같은 원본을 다른 곳에서 빌드한 모듈과 구별할 수 없었습니다. 지금은 378개 소스가 모두 들어갑니다. 플래그 내용은 같으므로 코드도 같습니다(빌드 시각과 build-id만 다름).
5. **USB ID `0bda:b831` 추가.** 원본 목록에는 `0bda:b851`, `3625:010b`, `7392:e611`만 있습니다.
6. **GCC 4.7 / Linux 3.18.**
   - `strscpy()`(4.3부터)를 `strlcpy()`로 대신합니다. 반환값을 쓰는 곳은 없습니다.
   - `rtw_warn_on()`이 u16 카운터에 atomic_t 연산을 썼습니다. GCC 4.7이 거부하고, ARM에서는 정렬이 맞지 않는 `ldrex`/`strex`가 됩니다. 보통의 증가로 바꿨습니다.

RF·송신 전력 표, 속도, A-MPDU는 원본 그대로입니다. 동시 모드(`CONFIG_CONCURRENT_MODE`)는 끕니다. 원본대로 켜 두면 넷디바이스가 둘 생기고, 핫스팟 서비스는 가장 새 `rtwlan` 인터페이스(두 번째 것)에 hostapd를 띄우게 됩니다. 88x2bu 빌드도 하나입니다.

### 모듈 인자

| 용도 | 인자 | 비고 |
|---|---|---|
| 인터페이스 이름 | `ifname=rtwlan%d` | 동시 모드를 꺼서 두 번째 인터페이스(`if2name`)는 생기지 않습니다 |
| 절전 | 없음 | IPS/LPS가 원본 `include/autoconf.h`에서 빠져 있어 항상 꺼져 있습니다(`rtw_ips_mode`, `rtw_lps_mode` 인자도 없음). |
| USB 자동 절전 | 없음 | probe에서 `usb_autopm_get_interface()`로 잡고 있어 드라이버가 붙어 있는 동안에는 자동 절전하지 않습니다. `rtw_switch_usb_mode`는 USB2/3 전환이며 기본 0(안 함)입니다. |
| NAPI / GRO | `rtw_en_napi=0 rtw_en_gro=0` | 둘 다 기본 1 |
| 국가 / 채널 계획 | `rtw_country_code=KR` (또는 `rtw_channel_plan=0x4B`) | 아래 참고 |
| 로그 | `rtw_drv_log_level`, `rtw_phl_log_level` | 기본 3(오류·경고) |

**국가 / 채널 계획.** 패키지는 `rtw_country_code=KR`로 올립니다([modules.txt](modules.txt)). 규제 정보는 드라이버 자체 DB에서 옵니다(`CONFIG_REGD_SRC_FROM_OS` 없음, `rtw_regd_src` 인자 없음).
- KR은 domain `0x4B`입니다. 5 GHz 149–165가 passive도 DFS도 아니어서 AP를 열 수 있습니다.
- 인자가 없으면 efuse 값을 씁니다. efuse도 쓸 수 없으면 worldwide(`0x7F`)입니다. worldwide는 149–177을 passive(NO_IR)로 둬서 그 채널에 AP를 열지 못합니다. hostapd의 "Could not set channel for kernel driver"와 맞는 증상입니다.
- 인자가 있으면 efuse보다 인자가 우선합니다(이 드라이버는 efuse의 "강제" 표시를 쓰지 않습니다).
- dmesg의 `rtw_rfctl_decide_init_chplan … chplan:0x4B`와 `/proc/net/rtl8851bu/<if>/chan_plan`으로 확인합니다.

### /proc/net/rtl8851bu/ (전역) 와 /proc/net/rtl8851bu/\<if\>/

- **읽어도 됨** (구조체 값만, 출력이 작음):
  - 전역: `ver_info`, `log_level`, `drv_cfg`(이 드라이버에서는 컴파일 상수뿐)
  - `<if>/`: `fwstate`, `mlmext_state`, `rf_info`, `chan`, `country_code`, `chan_plan`, `hw_info`, `hal_spec`, `usb_mode`, `napi_info`, `rx_ampdu`, `mac_addr`, `hang_info`, `disconnect_info`, `adapters_status`
  - `rx_signal`, `rx_stat`, `tx_stat`, `sta_tp_info`: 접속한 station만 돌며, 잠깐 spinlock을 잡습니다.
- **USB 입출력을 함** (트래픽 중이거나 동글을 뺄 때는 피함): `trx_info`(레지스터·EDCA를 읽음), `fw_info`, `mac_reg_dump`, `bb_reg_dump`, `bb_reg_dump_ex`, `rf_reg_dump`, `read_reg`, `efuse_map`, `mac_qinfo`, `sec_cam`, `dump_ax_valid_key`, `dump_ax_address_cam`, `dump_ax_security_cam`, `rsvd_page`
- **큰 표나 목록을 돎** (차에서 읽지 말 것):
  - 규제·채널 표: `country_chplan_map`, `country_list`, `chplan_id_list`, `chplan_country_list`, `chplan_test`, `global_op_class`, `cap_spt_op_class_ch`, `reg_spt_op_class_ch`, `cur_spt_op_class_ch`
  - 전력 표: `tx_power_by_rate`, `tx_power_limit`, `target_tx_power`, `hal_txpwr_info`, `tx_power_ext_info`
  - `all_sta_info`: station마다 200줄과 PHL 링 상태를 출력합니다.
  - `survey_info`: 스캔 결과 전체를 출력합니다.
- **쓰기:** `<if>/rx_ampdu`에 `0`을 쓰면 RX A-MPDU를 거부합니다(88x2bu 5번과 같은 효과). 차에서 문제가 생기면 다시 빌드하지 않고 시험할 수 있습니다. `write_reg`, `odm/phl_cmd`, `*_test`는 쓰지 마십시오.

### 확인한 것

- **차량 (2026-12-12, ev6kr.usbap 0.1.0·0.1.1):** AX900MINI가 잡히고 칩 정보까지 읽혔지만, 펌웨어 내려받기의 첫 USB 송신(`PLTFM_TX`)이 실패해 동글이 시작되지 않았습니다. 원인은 위 "커널 준비"의 `struct urb` 차이입니다(docs/ANALYSIS.md 51·52절).
- **차량 (2026-12-13, 0.1.2):** 펌웨어 내려받기와 칩 시작, `rtwlan0`, 핫스팟(WPA2, 5 GHz 149번, 20 MHz), iPhone 접속과 카플레이가 동작했습니다. 핫스팟이 떠 있을 때 뽑아도 헤드유닛은 계속 동작했습니다.
  - 뽑을 때 경고 두 개: `rtw_phl_wifi_role_free`의 `role_stop failed`(장치가 없어 당연함)와 `hal_bcn_deinit`의 "Call rtw_vmfree in atomic"(spin_lock_bh 안에서 vfree). 3.18의 `vfree()`는 softirq가 꺼진 상태(`in_interrupt()`)이면 해제를 작업 큐로 미루므로 문제가 되지 않습니다.
  - 핫스팟 시작 때 `rtw_hal_mac_delete_key : mac status 57`과 `MDL_ID(77)_FAIL - MSG_EVT_ID=74`(보안 키 명령)가 여러 번 나옵니다. hostapd가 빈 키 자리를 지우는 것이고, 4-way handshake와 암호화는 정상이었습니다.
- 아래는 빌드만으로 확인한 것입니다.
- `vermagic=3.18.24-tcc SMP preempt mod_unload ARMv7 p2v8`: 88x2bu와 같습니다.
- `.modinfo`에 `alias=usb:v0BDApB831d*dc*dsc*dp*icFFiscFFipFFin*`가 있습니다.
- 외부 심볼(`arm-eabi-nm -u`) 208개가 모두 이 설정의 linux-3.18.24에서 export됩니다. 차량 설정 심볼을 유지한 0.1.2 빌드도 목록이 같습니다(88x2bu 201개도 같음).
  - 88x2bu에 없는 13개: `___ratelimit` `cfg80211_ft_event` `dump_stack` `get_random_bytes` `jiffies_to_usecs` `kfree_skb_list` `kmalloc_caches` `kmem_cache_alloc_trace` `kstrtoint` `page_address` `rtnl_lock` `rtnl_unlock` `wiphy_rfkill_set_hw_state`
  - `EXPORT_SYMBOL`이 있는 오브젝트가 이 설정으로 빌드되는지 Makefile을 따라 확인했습니다. lib-y와 매크로로 export되는 것은 직접 확인했습니다.
  - 제조사 커널이 kernel.org와 다른 부분은 확인할 수 없습니다.
- 컴파일 경고는 40개입니다. `missing braces` 32개, `maybe-uninitialized` 5개(`rtw_vht.c` 1, `halrf_api.c` 4; 위 3번에서 고친 것 외), `%ld`/`size_t` 형식 2개(MP 시험 코드), C90 선언 위치 1개입니다. 88x2bu는 0개입니다.
- 88x2bu는 같은 파이프라인으로 다시 빌드했을 때 sha256까지 같습니다.
