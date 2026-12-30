#!/bin/bash
# Dominion Pod 원격 화면: XFCE 바탕화면 + TigerVNC + noVNC(웹, 포트 6080)
# 앱의 '컴퓨터 화면' 단추가 API exec 로 이 파일을 /runpod-volume/desktop/start.sh 에 써 넣고 돌린다.
# 켤 때마다 컨테이너 디스크가 지워지므로 패키지는 그때 다시 깖 (받은 .deb 는 볼륨에 보관해 두 번째부터 빠름).
# 잠금 2겹: 웹소켓 길에 긴 토큰(token), VNC 비밀번호(8자, VNC 규격 한계).
D=/runpod-volume/desktop
mkdir -p "$D/apt"
exec 9>"$D/.lock"; flock -n 9 || exit 0            # 두 번 눌러도 한 번만 돎
exec >>"$D/start.log" 2>&1
echo "== $(date -u +%FT%TZ) start"
st() { echo "$1" > "$D/state"; echo "state: $1"; }

V=$(md5sum "$0" | cut -c1-8)   # 이 파일이 바뀌면 화면을 다시 켜서 새 설정을 적용
if pgrep -x Xtigervnc >/dev/null && pgrep -f 'websockify.*6080' >/dev/null && [ "$(cat "$D/ver" 2>/dev/null)" = "$V" ]; then st ready; exit 0; fi

if ! command -v Xtigervnc >/dev/null || ! command -v websockify >/dev/null || ! command -v startxfce4 >/dev/null || [ ! -d /usr/share/themes/Adwaita-dark ]; then
  st installing
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq || { st "error: apt update"; exit 1; }
  apt-get install -y -qq --no-install-recommends -o Dir::Cache::Archives="$D/apt" \
    xfce4 xfce4-terminal xfce4-taskmanager mousepad thunar tigervnc-standalone-server tigervnc-tools \
    novnc python3-websockify dbus-x11 fonts-nanum gnome-themes-extra x11-xserver-utils xauth at-spi2-core \
    || { st "error: apt install"; exit 1; }
fi

st starting
[ -s "$D/passwd" ] || tr -dc 'A-Za-z0-9' </dev/urandom | head -c 8 > "$D/passwd"
[ -s "$D/token" ]  || tr -dc 'A-Za-z0-9' </dev/urandom | head -c 40 > "$D/token"
chmod 600 "$D/passwd" "$D/token"
mkdir -p ~/.vnc
vncpasswd -f < "$D/passwd" > ~/.vnc/passwd && chmod 600 ~/.vnc/passwd
cat > ~/.vnc/xstartup <<'EOF'
#!/bin/sh
unset SESSION_MANAGER DBUS_SESSION_BUS_ADDRESS
export XDG_SESSION_TYPE=x11 LANG=C.UTF-8
cd /runpod-volume
# 위 줄(패널)도 어둡게: 세션이 뜨면 xfce4-panel 의 어두운 모드를 켬
exec dbus-launch --exit-with-session sh -c '(sleep 6; xfconf-query -c xfce4-panel -p /panels/dark-mode -n -t bool -s true) & exec startxfce4'
EOF
chmod +x ~/.vnc/xstartup
# Dominion 모습: 검은 대리석 배경화면(앱 저장소 wallpaper.jpg) + 어두운 창 테마
[ -s "$D/wallpaper.jpg" ] || python3 -c "import urllib.request as u; u.urlretrieve('https://jake12733.github.io/dominion-pod/wallpaper.jpg', '$D/wallpaper.jpg')" || true
X=~/.config/xfce4/xfconf/xfce-perchannel-xml; mkdir -p "$X"
cat > "$X/xfce4-desktop.xml" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0"><property name="backdrop" type="empty"><property name="screen0" type="empty"><property name="monitorVNC-0" type="empty"><property name="workspace0" type="empty">
<property name="color-style" type="int" value="0"/><property name="image-style" type="int" value="5"/><property name="last-image" type="string" value="$D/wallpaper.jpg"/>
</property></property></property></property><property name="desktop-icons" type="empty"><property name="style" type="int" value="0"/></property></channel>
EOF
cat > "$X/xsettings.xml" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0"><property name="Net" type="empty"><property name="ThemeName" type="string" value="Adwaita-dark"/></property><property name="Gtk" type="empty"><property name="ApplicationPreferDarkTheme" type="bool" value="true"/></property></channel>
EOF
vncserver -kill :1 >/dev/null 2>&1; rm -f /tmp/.X1-lock /tmp/.X11-unix/X1
vncserver :1 -geometry 1600x900 -depth 24 -localhost yes -SecurityTypes VncAuth -rfbauth ~/.vnc/passwd -xstartup ~/.vnc/xstartup || { st "error: vnc"; exit 1; }
echo "$(cat "$D/token"): localhost:5901" > "$D/tokens"
pkill -f 'websockify.*6080' 2>/dev/null
nohup websockify --web /usr/share/novnc --token-plugin TokenFile --token-source "$D/tokens" 6080 >>"$D/websockify.log" 2>&1 &
for i in $(seq 1 20); do (exec 3<>/dev/tcp/127.0.0.1/6080) 2>/dev/null && break; sleep 0.5; done
echo "$V" > "$D/ver"
st ready
