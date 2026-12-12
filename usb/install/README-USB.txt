EV6 KR 무선 카플레이 USB 설치기
==============================

이 USB가 하는 일
  - 핫스팟 패키지 ev6kr.usbap(자체 동글 드라이버 포함)와 카플레이 모드 패키지
    hmgapi.wireless-carplay-kr을 설치하거나 업데이트합니다.
  - 그 전에, 대신하게 되는 이전 핫스팟을 지웁니다: ev6kr.usbap.sync, usbwifi.hotspot,
    이전 HMG-API 모드 usb-hotspot-kr. usbwifi.hotspot은 나중에 NEMESIS Package Store에서
    다시 설치할 수 있습니다.
  - 다음 경우에는 아무것도 바꾸지 않고 멈춥니다: NEMESIS가 1.17보다 오래됨, HMG-API가 없음,
    다른 무선 카플레이 패키지가 설치되어 있음(NEMESIS 관리자에서 먼저 지우세요).

준비
  1. HMG-API 1.1.0 → NEMESIS 1.17.3 순서로 올려 둡니다.
  2. HMG-API 앱 > Settings > "Check the map on this car"를 한 번 누릅니다.
  3. 동글(ipTIME AX900UA/AX900MINI, A3000mini)은 꽂아 둡니다.

쓰는 법
  1. 이 zip을 FAT32 USB의 최상위에 풉니다(NEMESIS.data가 USB 바로 아래에 있어야 함).
  2. USB 데이터 포트에 꽂고 "완료" 메시지를 기다립니다.
  3. 헤드유닛을 재시작합니다. 드라이버는 부팅할 때 올라갑니다.
  4. 결과는 USB의 CARPLAY-INSTALL-LOG.txt에 남습니다(차대번호, 일련번호, 전화, 핫스팟 이름과
     비밀번호는 적지 않습니다).

상태 보기
  NEMESIS 바로가기(화면 위에서 끌어내림)나 NEMESIS 관리자 > My Packages > USB Wi-Fi Hotspot
  (EV6 KR) > Launch: 핫스팟 상태가 토스트로 뜹니다. 드라이버를 올린 뒤 재부팅이 짧게 이어지면
  드라이버를 자동으로 꺼 둡니다. 그때 이 버튼을 누르면 다시 켭니다.

되돌리기 (usbwifi.hotspot으로)
  1. NEMESIS 관리자 > My Packages > USB Wi-Fi Hotspot (EV6 KR) > Uninstall
  2. NEMESIS Package Store에서 usbwifi.hotspot 설치
  3. ev6kr.usbap.sync 스틱(릴리스의 ev6kr.usbap.sync-<버전>-nemesis.zip)으로 동기화 패키지 설치
  4. 재시작
