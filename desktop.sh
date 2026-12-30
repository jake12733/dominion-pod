#!/bin/bash
# Dominion Pod 원격 화면: 일반 컴퓨터처럼 쓰는 바탕화면 (XFCE + TigerVNC + noVNC 웹, 포트 6080)
# 아래 작업표시줄(시작 단추 · 인터넷 · 파일 · 터미널 · 열린 창 · 시계), Firefox(한국어), 한국 시간, 검은 대리석 배경.
# 앱의 '컴퓨터 화면' 단추가 이 파일을 /runpod-volume/desktop/start.sh 로 받아 돌린다.
# 켤 때마다 컨테이너 디스크가 지워지므로 패키지는 그때 다시 깖 (받은 .deb 는 볼륨에 보관해 두 번째부터 빠름).
# 잠금 2겹: 웹소켓 길에 긴 토큰(token), VNC 비밀번호(8자, VNC 규격 한계).
D=/runpod-volume/desktop
mkdir -p "$D/apt"
exec 9>/tmp/dpod-desktop.lock; flock -n 9 || exit 0   # 두 번 눌러도 한 번만 돎 (네트워크 볼륨은 잠금이 남아 꼬여서 컨테이너 /tmp 에 둠)
exec >>"$D/start.log" 2>&1
echo "== $(date -u +%FT%TZ) start"
st() { echo "$1" > "$D/state"; echo "state: $1"; }

V=$(md5sum "$0" | cut -c1-8)   # 이 파일이 바뀌면 화면을 다시 켜서 새 설정을 적용
# 화면 크기·글자 배율: 앱이 그 기기 모니터에 맞춰 geom 에 "가로 세로 DPI" 를 써 줌 (예: 1920 1080 120 = 노트북 1080p 125%)
read GW GH GD < "$D/geom" 2>/dev/null; GW=${GW:-1600}; GH=${GH:-900}; GD=${GD:-96}
geom() {   # 켜진 화면을 끄지 않고 크기·배율만 바꿈 (열어 둔 창 유지)
  export DISPLAY=:1; xrandr --fb ${GW}x${GH} >/dev/null 2>&1
  B=$(tr '\0' '\n' < /proc/$(pgrep -x xfce4-session | head -1)/environ 2>/dev/null | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')
  [ -n "$B" ] && DBUS_SESSION_BUS_ADDRESS=$B xfconf-query -c xsettings -p /Xft/DPI -n -t int -s $GD
  [ -n "$B" ] && for m in monitorVNC-0 monitor0; do DBUS_SESSION_BUS_ADDRESS=$B xfconf-query -c xfce4-desktop -p /backdrop/screen0/$m/workspace0/last-image -n -t string -s "$D/wallpaper.jpg"; done
}
if pgrep -x Xtigervnc >/dev/null && pgrep -f 'websockify.*6080' >/dev/null && [ "$(cat "$D/ver" 2>/dev/null)" = "$V" ]; then geom; st ready; exit 0; fi

PKGS="xfce4 xfce4-terminal xfce4-taskmanager xfce4-whiskermenu-plugin mousepad thunar ristretto tigervnc-standalone-server tigervnc-tools
  novnc python3-websockify dbus-x11 fonts-nanum fonts-noto-color-emoji gnome-themes-extra x11-xserver-utils xauth at-spi2-core
  locales tzdata"
# 브라우저는 메모리 2GB 이상일 때만 (GPU 없이 켠 CPU 모드는 0.5코어 · 512MB 라 브라우저가 메모리 부족으로 멈춤)
MEM=$(cat /sys/fs/cgroup/memory.max 2>/dev/null); case "$MEM" in max|"") MEM=99999999999;; esac
BIG=0; [ "$MEM" -ge 2000000000 ] && BIG=1 && PKGS="$PKGS firefox firefox-l10n-ko"; echo "memory $MEM big=$BIG"
if ! dpkg -s $PKGS >/dev/null 2>&1; then
  st installing
  export DEBIAN_FRONTEND=noninteractive
  # Firefox: 우분투 기본판은 snap 이라 컨테이너에서 안 돌아서 Mozilla 공식 apt 저장소를 씀
  install -d -m 0755 /etc/apt/keyrings
  python3 -c "import urllib.request as u; u.urlretrieve('https://packages.mozilla.org/apt/repo-signing-key.gpg', '/etc/apt/keyrings/packages.mozilla.org.asc')" || true
  echo "deb [signed-by=/etc/apt/keyrings/packages.mozilla.org.asc] https://packages.mozilla.org/apt mozilla main" > /etc/apt/sources.list.d/mozilla.list
  printf 'Package: *\nPin: origin packages.mozilla.org\nPin-Priority: 1000\n' > /etc/apt/preferences.d/mozilla
  apt-get update -qq || { st "error: apt update"; exit 1; }
  apt-get install -y -qq --no-install-recommends -o Dir::Cache::Archives="$D/apt" $PKGS || { st "error: apt install"; exit 1; }
fi
# 한국 시간 · 한국어 (시계 · 날짜 · Firefox 메뉴)
ln -sf /usr/share/zoneinfo/Asia/Seoul /etc/localtime; echo Asia/Seoul > /etc/timezone; echo 'LANG=ko_KR.UTF-8' > /etc/default/locale
mkdir -p /usr/lib/firefox/distribution
echo '{"policies":{"RequestedLocales":["ko"],"DisableAppUpdate":true,"DontCheckDefaultBrowser":true,"OverrideFirstRunPage":"","Homepage":{"URL":"https://www.google.co.kr","StartPage":"homepage"}}}' > /usr/lib/firefox/distribution/policies.json
locale -a | grep -qi '^ko_KR.utf8' || { sed -i 's/^# *ko_KR.UTF-8/ko_KR.UTF-8/' /etc/locale.gen; grep -q '^ko_KR.UTF-8' /etc/locale.gen || echo 'ko_KR.UTF-8 UTF-8' >> /etc/locale.gen; locale-gen >/dev/null; }

st starting
[ -s "$D/passwd" ] || tr -dc 'A-Za-z0-9' </dev/urandom | head -c 8 > "$D/passwd"
[ -s "$D/token" ]  || tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40 > "$D/token"
chmod 600 "$D/passwd" "$D/token"
mkdir -p ~/.vnc
vncpasswd -f < "$D/passwd" > ~/.vnc/passwd && chmod 600 ~/.vnc/passwd
cat > ~/.vnc/xstartup <<'EOF'
#!/bin/sh
unset SESSION_MANAGER DBUS_SESSION_BUS_ADDRESS
export XDG_SESSION_TYPE=x11 LANG=ko_KR.UTF-8 LC_ALL=ko_KR.UTF-8 LANGUAGE=ko:en TZ=Asia/Seoul
# 컨테이너 안이라 Firefox 의 겹 보안 상자(sandbox)를 못 씀
export MOZ_DISABLE_CONTENT_SANDBOX=1 MOZ_DISABLE_GMP_SANDBOX=1 MOZ_DISABLE_RDD_SANDBOX=1 MOZ_DISABLE_SOCKET_PROCESS_SANDBOX=1
cd /runpod-volume
exec dbus-launch --exit-with-session startxfce4
EOF
chmod +x ~/.vnc/xstartup

# Dominion 모습: 검은 대리석 배경화면 + 시작 단추 문장 아이콘 (앱 저장소에서 받음) + 어두운 창 테마
for f in wallpaper.jpg icon-192.png; do [ -s "$D/$f" ] || python3 -c "import urllib.request as u; u.urlretrieve('https://jake12733.github.io/dominion-pod/$f', '$D/$f')" || true; done
X=~/.config/xfce4/xfconf/xfce-perchannel-xml; mkdir -p "$X"
cat > "$X/xfce4-desktop.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0"><property name="backdrop" type="empty"><property name="screen0" type="empty">$(for m in monitorVNC-0 monitor0; do echo "<property name=\"$m\" type=\"empty\"><property name=\"workspace0\" type=\"empty\"><property name=\"color-style\" type=\"int\" value=\"0\"/><property name=\"image-style\" type=\"int\" value=\"5\"/><property name=\"last-image\" type=\"string\" value=\"$D/wallpaper.jpg\"/></property></property>"; done)
</property></property>
<property name="desktop-icons" type="empty"><property name="style" type="int" value="2"/><property name="icon-size" type="uint" value="48"/>
<property name="file-icons" type="empty"><property name="show-filesystem" type="bool" value="false"/><property name="show-removable" type="bool" value="false"/></property></property></channel>
EOF
cat > "$X/xsettings.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0"><property name="Net" type="empty"><property name="ThemeName" type="string" value="Adwaita-dark"/><property name="IconThemeName" type="string" value="Adwaita"/></property>
<property name="Xft" type="empty"><property name="DPI" type="int" value="$GD"/><property name="Antialias" type="int" value="1"/><property name="HintStyle" type="string" value="hintslight"/><property name="RGBA" type="string" value="rgb"/></property>
<property name="Gtk" type="empty"><property name="ApplicationPreferDarkTheme" type="bool" value="true"/><property name="FontName" type="string" value="NanumGothic 10"/></property></channel>
EOF
WT=Default; [ $GD -ge 120 ] && WT=Default-hdpi; [ $GD -ge 180 ] && WT=Default-xhdpi
cat > "$X/xfwm4.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0"><property name="general" type="empty">
<property name="use_compositing" type="bool" value="false"/><property name="theme" type="string" value="$WT"/><property name="button_layout" type="string" value="O|HMC"/>
<property name="title_font" type="string" value="NanumGothic Bold 9"/><property name="placement_ratio" type="int" value="100"/><property name="workspace_count" type="int" value="1"/>
<property name="box_move" type="bool" value="false"/><property name="box_resize" type="bool" value="false"/><property name="cycle_preview" type="bool" value="false"/>
</property></channel>
EOF
# 작업표시줄: 윈도우처럼 아래 한 줄 (시작 · 인터넷 · 파일 · 터미널 | 열린 창 ……… 알림 · 시계 · 바탕화면 보기)
cat > "$X/xfce4-panel.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="dark-mode" type="bool" value="true"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=10;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="$((44*GD/96))"/>
      <property name="icon-size" type="uint" value="26"/>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/><value type="int" value="2"/><value type="int" value="3"/><value type="int" value="4"/><value type="int" value="5"/>
        <value type="int" value="6"/><value type="int" value="7"/><value type="int" value="8"/><value type="int" value="9"/><value type="int" value="10"/><value type="int" value="11"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="whiskermenu">
      <property name="button-icon" type="string" value="$D/icon-192.png"/>
      <property name="button-title" type="string" value="시작"/>
      <property name="show-button-title" type="bool" value="true"/>
    </property>
    <property name="plugin-2" type="string" value="separator"><property name="style" type="uint" value="0"/></property>
    <property name="plugin-3" type="string" value="launcher"><property name="items" type="array"><value type="string" value="$([ $BIG = 1 ] && echo firefox.desktop || echo taskmanager.desktop)"/></property></property>
    <property name="plugin-4" type="string" value="launcher"><property name="items" type="array"><value type="string" value="thunar.desktop"/></property></property>
    <property name="plugin-5" type="string" value="launcher"><property name="items" type="array"><value type="string" value="terminal.desktop"/></property></property>
    <property name="plugin-6" type="string" value="tasklist"><property name="grouping" type="uint" value="0"/><property name="show-labels" type="bool" value="true"/></property>
    <property name="plugin-7" type="string" value="separator"><property name="expand" type="bool" value="true"/><property name="style" type="uint" value="0"/></property>
    <property name="plugin-8" type="string" value="systray"><property name="square-icons" type="bool" value="true"/></property>
    <property name="plugin-9" type="string" value="clock">
      <property name="mode" type="uint" value="2"/>
      <property name="timezone" type="string" value="Asia/Seoul"/>
      <property name="digital-layout" type="uint" value="0"/>
      <property name="digital-time-format" type="string" value="%p %I:%M"/>
      <property name="digital-date-format" type="string" value="%Y-%m-%d"/>
    </property>
    <property name="plugin-10" type="string" value="separator"><property name="style" type="uint" value="0"/></property>
    <property name="plugin-11" type="string" value="showdesktop"/>
  </property>
</channel>
EOF
# 작업표시줄 실행 단추가 쓰는 바로가기 (파일 탐색기는 /runpod-volume 에서 열림)
L=~/.config/xfce4/panel; rm -rf "$L"/launcher-*; mkdir -p "$L/launcher-3" "$L/launcher-4" "$L/launcher-5"
if [ $BIG = 1 ]; then cp /usr/share/applications/firefox.desktop "$L/launcher-3/firefox.desktop"; else cp /usr/share/applications/xfce4-taskmanager.desktop "$L/launcher-3/taskmanager.desktop"; pkill -x firefox; fi
printf '[Desktop Entry]\nType=Application\nName=파일 탐색기\nIcon=system-file-manager\nExec=thunar /runpod-volume\n' > "$L/launcher-4/thunar.desktop"
printf '[Desktop Entry]\nType=Application\nName=터미널\nIcon=utilities-terminal\nExec=xfce4-terminal --working-directory=/runpod-volume\n' > "$L/launcher-5/terminal.desktop"
# 바탕화면 아이콘: 작업 폴더 두 곳
mkdir -p ~/Desktop; ln -sfn /runpod-volume ~/Desktop/runpod-volume; ln -sfn /fast ~/Desktop/fast

vncserver -kill :1 >/dev/null 2>&1; rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
vncserver :1 -geometry ${GW}x${GH} -dpi $GD -depth 24 -FrameRate 60 -localhost yes -SecurityTypes VncAuth -rfbauth ~/.vnc/passwd -xstartup ~/.vnc/xstartup 9>&- || { st "error: vnc"; exit 1; }
echo "$(cat "$D/token"): localhost:5901" > "$D/tokens"
pkill -f 'websockify.*6080' 2>/dev/null
nohup websockify --web /usr/share/novnc --token-plugin TokenFile --token-source "$D/tokens" 6080 >>"$D/websockify.log" 2>&1 9>&- &
for i in $(seq 1 20); do (exec 3<>/dev/tcp/127.0.0.1/6080) 2>/dev/null && break; sleep 0.5; done
echo "$V" > "$D/ver"
st ready
