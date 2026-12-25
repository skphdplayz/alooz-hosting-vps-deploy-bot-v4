#!/usr/bin/env bash
# ============================================================
#   ALOOZ HOSTING VPS BOT V5.3 - One-Click Installer + Runner
#   Dedicated KVM VPS • SSHX Restored • Server Whitelist
#   Made by SKPHDGAMER
#   Install:  curl -fsSL https://raw.githubusercontent.com/SKPHDGAMER/alooz-bot/main/install.sh | bash
# ============================================================
set -e

# ---------- 0. Safe directory setup (FIXED: no nested alooz-bot/alooz-bot) ----------
if [ ! -f "alooz_bot.py" ] && [ ! -d ".git" ]; then
    mkdir -p alooz-bot
    cd alooz-bot
    if [ ! -f "alooz_bot.py" ] && [ -n "${ALOOZ_REPO:-}" ]; then
        git clone "$ALOOZ_REPO" . 2>/dev/null || true
    fi
fi
# If we are already inside a bot dir (alooz_bot.py exists), stay here.
# Otherwise ensure we are in alooz-bot.
if [ ! -f "alooz_bot.py" ] && [ -d "alooz-bot" ]; then
    cd alooz-bot
fi
BOT_DIR="$(pwd)"

clear
echo "================================================================"
echo "   ALOOZ HOSTING VPS BOT V5.3 - INSTALLER"
echo "   Dedicated KVM VPS • SSHX • Server Whitelist"
echo "   Made by SKPHDGAMER"
echo "================================================================"
echo ""

# ---------- 1. System & Python ----------
if ! command -v python3 &>/dev/null; then
    echo "[*] Installing Python 3..."
    sudo apt-get update -qq
    sudo apt-get install -y python3 python3-pip python3-venv sshpass
else
    if ! dpkg -s python3-venv &>/dev/null || ! dpkg -s sshpass &>/dev/null || ! dpkg -s python3-pip &>/dev/null; then
        echo "[*] Installing python3-venv, python3-pip & sshpass..."
        sudo apt-get update -qq
        sudo apt-get install -y python3-pip python3-venv sshpass
    fi
fi

# ---------- 2. KVM / QEMU ----------
echo "[*] Checking KVM/QEMU..."
if ! command -v qemu-system-x86_64 &>/dev/null || ! command -v virt-install &>/dev/null; then
    echo "[*] Installing KVM/QEMU + libvirt (dedicated VPS backend)..."
    sudo apt-get update -qq
    sudo apt-get install -y qemu-kvm libvirt-daemon-system libvirt-clients \
        bridge-utils virtinst virt-manager cloud-image-utils genisoimage \
        cpu-checker wget curl 2>/dev/null || \
    sudo apt-get install -y qemu-system-x86 libvirt-daemon bridge-utils virtinst \
        cloud-image-utils genisoimage wget curl 2>/dev/null || true
    sudo systemctl enable --now libvirtd 2>/dev/null || true
fi

if sudo test -c /dev/kvm 2>/dev/null; then
    echo "[✓] KVM acceleration available."
else
    echo "[!] KVM not available — Docker hardened fallback will be used."
fi

# ---------- 3. Docker (fallback + tooling) ----------
if ! command -v docker &>/dev/null; then
    echo "[*] Installing Docker (fallback backend)..."
    curl -fsSL https://get.docker.com | sudo sh || {
        echo "[!] Docker install failed; continuing without Docker."
    }
    sudo usermod -aG docker "${USER:-$(whoami)}" || true
    echo "[!] Docker installed. You may need to log out/in."
fi
if ! sudo docker info &>/dev/null && ! docker info &>/dev/null; then
    echo "[!] Starting Docker daemon..."
    sudo systemctl enable --now docker 2>/dev/null || sudo service docker start 2>/dev/null || true
fi

# ---------- 4. requirements.txt ----------
if [ ! -f requirements.txt ]; then
    cat > requirements.txt <<'REQEOF'
discord.py>=2.4.0
python-dotenv>=1.0.0
REQEOF
fi

# ---------- 5. Python packages ----------
echo "[*] Creating virtual environment..."
python3 -m venv venv
# shellcheck disable=SC1091
source venv/bin/activate
echo "[*] Installing Python packages..."
python3 -m pip install --upgrade pip -q
python3 -m pip install -r requirements.txt -q

# ---------- 6. Bot code ----------
if [ ! -f alooz_bot.py ]; then
    echo "[*] Creating alooz_bot.py..."
    cat > alooz_bot.py <<'BOTEOF'
#!/usr/bin/env python3
"""
ALOOZ HOSTING VPS Deploy Bot V5.3
- Dedicated KVM/QEMU VPS + Docker hardened fallback
- SSHX web terminal restored
- Server whitelist (auto-leave non-allowed guilds)
- 90+ commands
- Interactive terminal menu
"""
import os, sys, re, time, json, sqlite3, secrets, string, asyncio, logging, shutil
import platform, subprocess, socket, random, threading, uuid, ipaddress
from pathlib import Path
from typing import Optional, List, Dict, Tuple
import discord
from discord.ext import commands, tasks
from discord import app_commands
from dotenv import load_dotenv

BASE = Path(__file__).resolve().parent
ENV_FILE = BASE / '.env'
DB_FILE = BASE / 'alooz_vps.db'
LOG_FILE = BASE / 'bot.log'
IMAGE_DIR = BASE / 'images'
IMAGE_DIR.mkdir(exist_ok=True)

load_dotenv(ENV_FILE)

def _parse_guild_ids(raw: str) -> set:
    out = set()
    for tok in (raw or '').replace(' ', ',').split(','):
        tok = tok.strip()
        if tok.isdigit():
            out.add(int(tok))
    return out

TOKEN = os.getenv('DISCORD_TOKEN', '').strip()
OWNER_ID = int(os.getenv('OWNER_ID', '0') or 0)
PREFIX = os.getenv('BOT_PREFIX', '!')
PORT_START = int(os.getenv('PORT_START', '20000'))
PORT_END = int(os.getenv('PORT_END', '20999'))
SERVER_IP = os.getenv('SERVER_IP', 'YOUR_SERVER_IP')
MAX_VPS_PER_USER = int(os.getenv('MAX_VPS_PER_USER', '3'))
VPS_BACKEND = os.getenv('VPS_BACKEND', 'auto')
VM_IP_START = os.getenv('VM_IP_START', '10.20.0.10')
ALLOWED_GUILDS = _parse_guild_ids(os.getenv('ALLOWED_GUILD_IDS', ''))
STRICT_GUILD = os.getenv('STRICT_GUILD', '1').strip() not in ('0','false','no')
VERSION = '5.3'
BOT_START = time.time()

logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [%(levelname)s] %(name)s: %(message)s',
    handlers=[logging.FileHandler(LOG_FILE), logging.StreamHandler()]
)
log = logging.getLogger('alooz')

class C:
    CYAN='\033[96m'; GREEN='\033[92m'; YELLOW='\033[93m'; RED='\033[91m'
    BLUE='\033[94m'; MAGENTA='\033[95m'; BOLD='\033[1m'; RESET='\033[0m'; CLEAR='\033[2J\033[H'

# ==================== STARTUP ANIMATION ====================
def play_startup_animation():
    banner = r"""
    ╔═══════════════════════════════════════════════════════════╗
    ║      █████╗ ██╗      ██████╗  ██████╗ ███████╗            ║
    ║     ██╔══██╗██║     ██╔═══██╗██╔═══██╗╚══███╔╝            ║
    ║     ███████║██║     ██║   ██║██║   ██║  ███╔╝             ║
    ║     ██╔══██║██║     ██║   ██║██║   ██║ ███╔╝              ║
    ║     ██║  ██║███████╗╚██████╔╝╚██████╔╝███████╗            ║
    ║     ╚═╝  ╚═╝╚══════╝ ╚═════╝  ╚═════╝ ╚══════╝            ║
    ║              H O S T I N G   •   V P S                    ║
    ╚═══════════════════════════════════════════════════════════╝
    """
    frames = [
        "  [■□□□□□□□□□]  0%   Initializing ALOOZ CORE...",
        "  [■■■□□□□□□□] 25%   Detecting KVM / QEMU...",
        "  [■■■■■□□□□□] 45%   Preparing VM backend...",
        "  [■■■■■■■□□□] 65%   Connecting to Discord API...",
        "  [■■■■■■■■□□] 85%   Loading 90+ commands...",
        "  [■■■■■■■■■■] 100%  ALOOZ HOSTING ready! 🚀",
    ]
    print(C.CYAN + banner + C.RESET)
    for f in frames:
        print(C.GREEN + f + C.RESET); time.sleep(0.3)
    print(C.YELLOW + "=" * 63)
    print(f"  ALOOZ HOSTING VPS DEPLOY BOT v{VERSION} — Made by SKPHDGAMER")
    print("=" * 63 + C.RESET + "\n")

# ==================== ENV HELPERS ====================
def save_env(values):
    existing = {}
    if ENV_FILE.exists():
        for line in ENV_FILE.read_text().splitlines():
            if '=' in line and not line.strip().startswith('#'):
                k,v = line.split('=',1); existing[k.strip()] = v.strip()
    existing.update(values)
    ENV_FILE.write_text('\n'.join(f'{k}={v}' for k,v in existing.items()) + '\n')

def ask_credentials():
    global TOKEN, OWNER_ID, ALLOWED_GUILDS
    print(C.YELLOW + "\n┌─────────────────────────────────────────────┐")
    print("│   ALOOZ HOSTING — FIRST TIME SETUP          │")
    print("└─────────────────────────────────────────────┘" + C.RESET)
    need_t = not TOKEN or len(TOKEN) < 20
    need_o = OWNER_ID <= 0
    if need_t:
        print(C.CYAN + "\n[1/3] Enter Discord Bot Token:" + C.RESET)
        while True:
            tok = input(C.GREEN + "      Token: " + C.RESET).strip()
            if len(tok) < 20: print(C.RED + "      ❌ Too short." + C.RESET); continue
            TOKEN = tok; break
    else: print(C.GREEN + "\n✅ Token already set." + C.RESET)
    if need_o:
        print(C.CYAN + "\n[2/3] Enter Owner Discord ID (numeric):" + C.RESET)
        while True:
            try:
                oid = int(input(C.GREEN + "      Owner ID: " + C.RESET).strip())
                if oid <= 0: raise ValueError
                OWNER_ID = oid; break
            except ValueError: print(C.RED + "      ❌ Invalid." + C.RESET)
    else: print(C.GREEN + "\n✅ Owner ID already set." + C.RESET)
    if not ALLOWED_GUILDS:
        print(C.CYAN + "\n[3/3] Allowed Discord Server (Guild) IDs — comma separated (blank = allow all):" + C.RESET)
        raw = input(C.GREEN + "      Guild IDs: " + C.RESET).strip()
        ALLOWED_GUILDS = _parse_guild_ids(raw)
    else:
        print(C.GREEN + f"\n✅ Allowed guilds: {sorted(ALLOWED_GUILDS)}" + C.RESET)
    save_env({
        'DISCORD_TOKEN':TOKEN,'OWNER_ID':str(OWNER_ID),'BOT_PREFIX':PREFIX,
        'PORT_START':str(PORT_START),'PORT_END':str(PORT_END),
        'SERVER_IP':SERVER_IP,'MAX_VPS_PER_USER':str(MAX_VPS_PER_USER),
        'VPS_BACKEND':VPS_BACKEND,'VM_IP_START':VM_IP_START,
        'ALLOWED_GUILD_IDS':','.join(str(g) for g in sorted(ALLOWED_GUILDS)),
        'STRICT_GUILD':'1' if STRICT_GUILD else '0',
    })
    print(C.GREEN + "\n✅ Credentials saved." + C.RESET); time.sleep(1)

# ==================== DATABASE ====================
SCHEMA = '''
CREATE TABLE IF NOT EXISTS vps(
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    owner_id INTEGER NOT NULL,
    name TEXT UNIQUE NOT NULL,
    backend TEXT NOT NULL DEFAULT 'docker',
    container TEXT,
    vm_name TEXT,
    vm_uuid TEXT,
    mac TEXT,
    ip TEXT,
    ram_mb INTEGER NOT NULL,
    cpu REAL NOT NULL,
    disk_gb INTEGER NOT NULL,
    ssh_port INTEGER UNIQUE,
    password TEXT NOT NULL,
    image TEXT NOT NULL,
    os_type TEXT DEFAULT 'ubuntu',
    suspended INTEGER DEFAULT 0,
    locked INTEGER DEFAULT 0,
    autostart INTEGER DEFAULT 1,
    created INTEGER NOT NULL,
    expires INTEGER DEFAULT 0,
    label TEXT DEFAULT '',
    notes TEXT DEFAULT '',
    bandwidth_gb REAL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS admins(user_id INTEGER PRIMARY KEY, added_by INTEGER NOT NULL, created INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE IF NOT EXISTS logs(id INTEGER PRIMARY KEY AUTOINCREMENT, action TEXT, actor INTEGER, target TEXT, ts INTEGER);
CREATE TABLE IF NOT EXISTS snapshots(id INTEGER PRIMARY KEY AUTOINCREMENT, vps_id INTEGER, name TEXT, path TEXT, created INTEGER);
CREATE TABLE IF NOT EXISTS guilds(guild_id INTEGER PRIMARY KEY, added_by INTEGER NOT NULL, created INTEGER NOT NULL);
'''
conn = sqlite3.connect(DB_FILE, check_same_thread=False)
conn.row_factory = sqlite3.Row
conn.executescript(SCHEMA); conn.commit()

def q(sql, args=(), one=False):
    cur = conn.execute(sql, args); rows = cur.fetchall(); conn.commit()
    return (rows[0] if rows else None) if one else rows

def insert_and_get_id(sql, args=()):
    """FIXED: safely return last inserted row id."""
    cur = conn.execute(sql, args)
    conn.commit()
    return cur.lastrowid

def log_action(action, actor, target=""):
    q('INSERT INTO logs(action,actor,target,ts) VALUES(?,?,?,?)', (action,actor,str(target),int(time.time())))

def owner(uid): return OWNER_ID != 0 and uid == OWNER_ID
def admin(uid): return owner(uid) or q('SELECT 1 FROM admins WHERE user_id=?', (uid,), True) is not None
def password(n=20): return ''.join(secrets.choice(string.ascii_letters+string.digits) for _ in range(n))

def allowed_guild(gid: int) -> bool:
    if not STRICT_GUILD: return True
    if not ALLOWED_GUILDS: return True
    if gid in ALLOWED_GUILDS: return True
    return q('SELECT 1 FROM guilds WHERE guild_id=?', (gid,), True) is not None

# ==================== shell ====================
def run(*args, timeout=120, check=True):
    p = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if check and p.returncode:
        raise RuntimeError((p.stderr or p.stdout or 'Command failed').strip()[-1200:])
    return p.stdout.strip()

def run_sudo(*args, timeout=120, check=True):
    return run('sudo', *args, timeout=timeout, check=check)

def docker_ok():
    try: run('docker','info',timeout=15); return True
    except Exception: return False

def kvm_available() -> bool:
    if not Path('/dev/kvm').exists(): return False
    if not shutil.which('virt-install'): return False
    try: run_sudo('virsh','list','--all', timeout=10); return True
    except Exception: return False

def backend() -> str:
    if VPS_BACKEND == 'kvm': return 'kvm'
    if VPS_BACKEND == 'docker': return 'docker'
    return 'kvm' if kvm_available() else 'docker'

def host_stats():
    mem = {}
    try:
        for line in Path('/proc/meminfo').read_text().splitlines():
            k,v=line.split(':',1); mem[k]=int(v.strip().split()[0])
    except Exception: pass
    du=shutil.disk_usage('/')
    try: load=os.getloadavg()
    except Exception: load=(0,0,0)
    return {'cpu':os.cpu_count() or 1,'ram_total':mem.get('MemTotal',0)//1024,
            'ram_free':mem.get('MemAvailable',0)//1024,
            'disk_total':du.total//1024**3,'disk_free':du.free//1024**3,'load':load}

def get_vps(vid): return q('SELECT * FROM vps WHERE id=?', (vid,), True)
def get_vps_by_name(n): return q('SELECT * FROM vps WHERE name=?', (n,), True)

def free_port():
    used={r['ssh_port'] for r in q('SELECT ssh_port FROM vps')}
    for p in range(PORT_START, PORT_END+1):
        if p not in used:
            s=socket.socket()
            try: s.bind(('0.0.0.0',p)); s.close(); return p
            except OSError: s.close()
    return None

def free_ip():
    used = {r['ip'] for r in q('SELECT ip FROM vps WHERE ip IS NOT NULL')}
    base = ipaddress.ip_address(VM_IP_START)
    for i in range(1, 250):
        cand = str(base + i)
        if cand not in used: return cand
    return None

def vps_status(r) -> str:
    if r['backend'] == 'docker' and r['container']:
        try: return run('docker','inspect','-f','{{.State.Status}}',r['container'],timeout=15) or 'missing'
        except Exception: return 'missing'
    if r['backend'] == 'kvm' and r['vm_name']:
        try:
            out = run_sudo('virsh','domstate',r['vm_name'], timeout=15, check=False)
            return {'running':'running','shut off':'stopped','paused':'paused','crashed':'crashed'}.get(out.strip(), out.strip() or 'unknown')
        except Exception: return 'missing'
    return 'missing'

# ==================== SSHX ====================
def get_sshx_link(port, pw, host='127.0.0.1'):
    """Install sshx.io inside the VPS and return the shareable web terminal URL."""
    try:
        # FIXED: use -o ConnectTimeout and BatchMode fallback; sshpass required.
        if not shutil.which('sshpass'):
            log.error('sshpass not installed — cannot generate SSHX link.')
            return None
        cmd = (
            f"sshpass -p '{pw}' ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null "
            f"-o ConnectTimeout=10 -p {port} root@{host} 'curl -sL sshx.io/get | bash -s' | "
            f"grep -o 'https://sshx.io/s/[a-zA-Z0-9]*' | head -n 1"
        )
        out = run('bash', '-c', cmd, timeout=60, check=False)
        if out and 'sshx.io/s/' in out:
            return out.strip()
        return None
    except Exception as e:
        log.error(f"SSHX error: {e}")
        return None

# ==================== DOCKER BACKEND ====================
BOOT_DOCKER = r'''set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq openssh-server sudo curl wget nano htop git net-tools iputils-ping ca-certificates >/dev/null
mkdir -p /run/sshd
PW="$ROOT_PASSWORD"
echo "root:$PW" | chpasswd
sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
sed -i 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
userdel -r ubuntu 2>/dev/null || true
exec /usr/sbin/sshd -D -e'''

def docker_create(name, image, ram, cpu, disk, port, pw):
    args = [
        'docker','run','-d','--name',name,'--hostname',name,
        '--restart','unless-stopped',
        '--memory',f'{ram}m','--memory-swap',f'{ram}m',
        '--cpus',str(cpu),
        '--pids-limit','2048',
        '--security-opt','no-new-privileges:true',
        '--cap-drop','ALL',
        '--cap-add','CHOWN','--cap-add','SETUID','--cap-add','SETGID',
        '--cap-add','DAC_OVERRIDE','--cap-add','NET_BIND_SERVICE',
        '--cap-add','SYS_CHROOT',   # FIXED: sshd privsep needs SYS_CHROOT
        # FIXED: removed invalid --read-only=false
        '-p',f'{port}:22',
        '-e',f'ROOT_PASSWORD={pw}',
        '--label','alooz.vps=1',
        '--tmpfs','/tmp:rw,noexec,nosuid,size=64m',
        image, 'bash', '-lc', BOOT_DOCKER
    ]
    run(*args, timeout=900)

# ==================== KVM BACKEND ====================
UBUNTU_CLOUD = {
    'ubuntu:22.04': 'https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img',
    'ubuntu:24.04': 'https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img',
    'debian:12':    'https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-generic-amd64.qcow2',
}

def ensure_cloud_image(image: str) -> Path:
    if image not in UBUNTU_CLOUD:
        raise RuntimeError(f'Unsupported image: {image}')
    target = IMAGE_DIR / (UBUNTU_CLOUD[image].split('/')[-1])
    if target.exists(): return target
    log.info('Downloading cloud image %s', image)
    run('wget','-q','-O',str(target), UBUNTU_CLOUD[image], timeout=1800)
    return target

def kvm_create(vm_name, ram, cpu, disk, image, pw, ip):
    src = ensure_cloud_image(image)
    disk_path = IMAGE_DIR / f'{vm_name}.qcow2'
    seed_path = IMAGE_DIR / f'{vm_name}-seed.iso'
    run('cp', str(src), str(disk_path))
    run('qemu-img','resize', str(disk_path), f'{disk}G', timeout=120)
    user_data = f'''#cloud-config
hostname: {vm_name}
users:
  - name: root
    lock_passwd: false
    plain_text_passwd: "{pw}"
    ssh_pwauth: true
chpasswd:
  expire: false
  list: |
    root:{pw}
ssh_pwauth: true
disable_root: false
runcmd:
  - sed -i 's/^#\\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config
  - sed -i 's/^#\\?PasswordAuthentication.*/PasswordAuthentication yes/' /etc/ssh/sshd_config
  - systemctl restart ssh 2>/dev/null || systemctl restart sshd 2>/dev/null || true
'''
    meta_data = f'instance-id: {vm_name}\nlocal-hostname: {vm_name}\n'
    ud = IMAGE_DIR / f'{vm_name}-user-data'
    md = IMAGE_DIR / f'{vm_name}-meta-data'
    ud.write_text(user_data); md.write_text(meta_data)
    run('cloud-localds', str(seed_path), str(ud), str(md), timeout=60)

    mac = '52:54:00:%02x:%02x:%02x' % (random.randint(0,255), random.randint(0,255), random.randint(0,255))
    os_variant = 'ubuntu22.04' if 'ubuntu' in image else 'debian12'
    cmd = [
        'virt-install','--name',vm_name,
        '--memory',str(ram),'--vcpus',str(max(1,int(round(cpu)))),
        '--disk',f'path={disk_path},format=qcow2,bus=virtio',
        '--disk',f'path={seed_path},device=cdrom',
        '--os-variant',os_variant,
        '--network',f'network=default,model=virtio,mac={mac}',
        '--graphics','none','--console','pty,target_type=serial',
        '--noautoconsole','--import','--wait','0'   # FIXED: -1 hangs; 0 = don't wait
    ]
    try:
        run_sudo(*cmd, timeout=900)
    except Exception:
        # FIXED: fallback if os-variant unsupported
        cmd[cmd.index('--os-variant')+1] = 'detect=on,name=ubuntu22.04'
        run_sudo(*cmd, timeout=900)
    return {'mac': mac, 'ip': ip, 'disk_path': str(disk_path)}

def vps_create(owner_id, ram, cpu, disk, image, label=''):
    if backend() == 'kvm':
        name = 'alooz-vm-' + secrets.token_hex(4)
        pw = password()
        ip = free_ip()
        meta = kvm_create(name, ram, cpu, disk, image, pw, ip)
        vid = insert_and_get_id(
            'INSERT INTO vps(owner_id,name,backend,vm_name,vm_uuid,mac,ip,ram_mb,cpu,disk_gb,password,image,created,label) '
            'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)',
            (owner_id, name, 'kvm', name, str(uuid.uuid4()), meta['mac'], ip, ram, cpu, disk, pw, image, int(time.time()), label)
        )
        return get_vps(vid)
    else:
        name = 'alooz-vps-' + secrets.token_hex(4)
        pw = password()
        port = free_port()
        if not port: raise RuntimeError('No free SSH port.')
        run('docker','pull',image,timeout=900)
        docker_create(name, image, ram, cpu, disk, port, pw)
        vid = insert_and_get_id(
            'INSERT INTO vps(owner_id,name,backend,container,ram_mb,cpu,disk_gb,ssh_port,password,image,created,label) '
            'VALUES(?,?,?,?,?,?,?,?,?,?,?,?)',
            (owner_id, name, 'docker', name, ram, cpu, disk, port, pw, image, int(time.time()), label)
        )
        return get_vps(vid)

# ==================== VPS EMBED ====================
def embed_vps(r, secret=False, sshx=None, stats_text=None):
    st = vps_status(r)
    e=discord.Embed(title=f'ALOOZ HOSTING • VPS #{r["id"]}' + (f' — {r["label"]}' if r['label'] else ''),
                    color=discord.Color.green() if st=='running' else discord.Color.orange())
    e.add_field(name='Status', value=('🟢 ' if st=='running' else '🔴 ')+st, inline=True)
    e.add_field(name='Backend', value=r['backend'].upper(), inline=True)
    e.add_field(name='Owner', value=f'<@{r["owner_id"]}>', inline=True)
    e.add_field(name='Resources',
                value=f'RAM: {r["ram_mb"]} MB\nCPU: {r["cpu"]} core\nDisk: {r["disk_gb"]} GB',
                inline=True)
    e.add_field(name='OS', value=r['image'], inline=True)
    if r['backend']=='kvm':
        e.add_field(name='VM IP', value=f'`{r["ip"] or "dhcp"}`', inline=False)
        e.add_field(name='SSH', value=f'`ssh root@{r["ip"] or SERVER_IP} -p 22`', inline=False)
    else:
        e.add_field(name='SSH', value=f'`ssh root@{SERVER_IP} -p {r["ssh_port"]}`', inline=False)
    if r['suspended']: e.add_field(name='⚠️', value='**SUSPENDED**', inline=False)
    if r['locked']: e.add_field(name='🔒', value='**LOCKED**', inline=False)
    if secret: e.add_field(name='Root password', value=f'||{r["password"]}||', inline=False)
    if sshx: e.add_field(name='🖥️ SSHX Web Terminal', value=f'[Click to Connect]({sshx})', inline=False)
    if st=='running' and r['backend']=='docker' and stats_text:
        e.add_field(name='Live usage', value=stats_text, inline=False)
    e.set_footer(text='Made by SKPHDGAMER • ALOOZ HOSTING • v'+VERSION)
    return e

def get_stats(name):
    try:
        return run('docker','stats','--no-stream','--format',
                   'CPU {{.CPUPerc}} | RAM {{.MemUsage}} | NET {{.NetIO}} | PIDS {{.PIDs}}',
                   name, timeout=20)
    except Exception: return 'Stats unavailable.'

# ==================== DISCORD BOT ====================
intents = discord.Intents.default()
intents.message_content = True
intents.members = True
intents.guilds = True
bot = commands.Bot(command_prefix=commands.when_mentioned_or(PREFIX), intents=intents, help_command=None)

def require_admin():
    async def pred(ctx):
        if not admin(ctx.author.id): raise commands.CheckFailure('Only ALOOZ admins can use this command.')
        return True
    return commands.check(pred)

def require_owner():
    async def pred(ctx):
        if not owner(ctx.author.id): raise commands.CheckFailure('Only the bot owner can use this command.')
        return True
    return commands.check(pred)

async def send(ctx, text=None, embed=None): await ctx.reply(content=text, embed=embed, mention_author=False)
def permitted(uid, r): return admin(uid) or r['owner_id'] == uid

@bot.event
async def on_ready():
    log.info('Ready: %s (%s)', bot.user, bot.user.id)
    try: await bot.tree.sync()
    except Exception: log.exception('Slash sync failed')
    try:
        await bot.change_presence(activity=discord.Activity(type=discord.ActivityType.watching,
                                                            name='ALOOZ HOSTING VPS'))
    except Exception: pass
    print(C.GREEN + f"\n✅ Bot logged in as {bot.user} | {len(bot.commands)} commands | backend={backend()}" + C.RESET)
    print(C.GREEN + f"   Allowed guilds: {sorted(ALLOWED_GUILDS) or '(all — open mode)'}" + C.RESET)
    if not status_loop.is_running(): status_loop.start()

@bot.event
async def on_guild_join(guild: discord.Guild):
    if allowed_guild(guild.id):
        log.info('Joined allowed guild %s (%s)', guild.name, guild.id)
        try:
            if guild.system_channel:
                await guild.system_channel.send(
                    f'✅ **ALOOZ HOSTING** joined! Use `{PREFIX}help` or `{PREFIX}commands`.'
                )
        except Exception: pass
        return
    log.warning('Joined NON-allowed guild %s (%s) — leaving.', guild.name, guild.id)
    try:
        if guild.owner:
            await guild.owner.send(
                f"👋 Sorry, this bot is private and only runs in authorised servers.\n"
                f"Server `{guild.name}` (`{guild.id}`) is not whitelisted. Bot is leaving."
            )
    except Exception: pass
    try: await guild.leave()
    except Exception: log.exception('Failed to leave guild %s', guild.id)

@bot.event
async def on_command_error(ctx, error):
    if isinstance(error, commands.CommandNotFound): return
    if ctx.guild and not allowed_guild(ctx.guild.id):
        try: await ctx.guild.leave()
        except Exception: pass
        return
    msg = str(error) if isinstance(error,(commands.CheckFailure,commands.BadArgument,
                                            commands.MissingRequiredArgument)) else 'Command failed. Check logs.'
    if not isinstance(error,(commands.CheckFailure,commands.BadArgument,commands.MissingRequiredArgument)):
        log.exception('Prefix command error', exc_info=error)
    await send(ctx, f'❌ {msg}')

@bot.tree.error
async def on_app_command_error(interaction: discord.Interaction, error):
    if interaction.guild and not allowed_guild(interaction.guild.id):
        try: await interaction.guild.leave()
        except Exception: pass
        return
    if isinstance(error, app_commands.CommandInvokeError):
        error = error.original
    msg = str(error) if isinstance(error, app_commands.CheckFailure) else 'Command failed. Check logs.'
    try:
        if interaction.response.is_done():
            await interaction.followup.send(f'❌ {msg}', ephemeral=True)
        else:
            await interaction.response.send_message(f'❌ {msg}', ephemeral=True)
    except Exception: pass

@tasks.loop(minutes=5)
async def status_loop():
    try:
        if not bot.is_ready(): return
        n = q('SELECT COUNT(*) n FROM vps', one=True)['n']
        await bot.change_presence(activity=discord.Activity(type=discord.ActivityType.watching,
                                                            name=f'{n} VPS • ALOOZ HOSTING'))
        for g in list(bot.guilds):
            if not allowed_guild(g.id):
                log.warning('Sweeping non-allowed guild %s (%s)', g.name, g.id)
                try: await g.leave()
                except Exception: pass
    except Exception: pass

# ==================== HELP ====================
@bot.hybrid_command(name='commands', aliases=['help'])
async def commands_cmd(ctx):
    e = discord.Embed(title='ALOOZ HOSTING • Commands (90+)', color=discord.Color.blurple())
    e.add_field(name='👤 User (22)',
        value=f'`{PREFIX}myvps` `{PREFIX}vps` `{PREFIX}ssh` `{PREFIX}resshx` `{PREFIX}info` `{PREFIX}stats` `{PREFIX}logs` '
              f'`{PREFIX}start` `{PREFIX}stop` `{PREFIX}restart` `{PREFIX}reboot` `{PREFIX}password` `{PREFIX}myusage` '
              f'`{PREFIX}limitable` `{PREFIX}ping` `{PREFIX}uptime` `{PREFIX}ip` `{PREFIX}serverinfo` '
              f'`{PREFIX}expiry` `{PREFIX}renew` `{PREFIX}autostart` `{PREFIX}rename`', inline=False)
    if admin(ctx.author.id):
        e.add_field(name='🛡️ Admin (38)',
            value=f'`deploy` `listall` `delete` `suspend` `unsuspend` `resize` `exec` `rebuild` '
                  f'`vpsbyuser` `finduser` `bulkstop` `bulkstart` `broadcast` `node` `logsdb` '
                  f'`backup` `restore` `adminlist` `botstatus` `label` `note` `reinstall` '
                  f'`migrate-node` `clone` `snapshot` `restore-snap` `diskusage` `top` `portcheck` '
                  f'`refreship` `iplist` `vpshealth` `lockvps` `unlockvps` `changeos` '
                  f'`bandwidth` `vnc` `migrate`', inline=False)
        e.add_field(name='🎁 User+Admin (8)',
            value=f'`rename` `label` `note` `backup` `restore` `stats` `ssh` `vps`', inline=False)
    if owner(ctx.author.id):
        e.add_field(name='👑 Owner (17)',
            value=f'`adminadd` `adminremove` `ownerinfo` `setip` `setprefix` `setmaxvps` '
                  f'`reload` `shutdown` `dbstats` `purge` `eval` `dbquery` `broadcastall` `resetall` '
                  f'`setguild` `removeguild` `guildlist`', inline=False)
    e.add_field(name='🎲 Fun (6)',
        value=f'`coinflip` `dice` `random` `quote` `8ball` `choose`', inline=False)
    e.set_footer(text='Made by SKPHDGAMER • v'+VERSION + ' • SSHX + Server whitelist')
    await ctx.reply(embed=e, mention_author=False)

# ==================== BASIC ====================
@bot.hybrid_command(name='ping')
async def ping(ctx): await send(ctx, f'🏓 Pong: `{round(bot.latency*1000)} ms`')

@bot.hybrid_command(name='latency')
async def latency(ctx):
    t = time.time(); msg = await ctx.reply('Testing...', mention_author=False)
    diff = (time.time()-t)*1000
    await msg.edit(content=f'📡 Gateway: `{round(bot.latency*1000)} ms` | RTT: `{diff:.0f} ms`')

@bot.hybrid_command(name='uptime')
async def uptime(ctx):
    try:
        with open('/proc/uptime') as f: sec = float(f.read().split()[0])
    except Exception: sec = time.time()-BOT_START
    d,rem = divmod(int(sec),86400); h,rem = divmod(rem,3600); m,s = divmod(rem,60)
    await send(ctx, f'⏱️ Host: `{d}d {h}h {m}m {s}s` | Bot uptime: `{int(time.time()-BOT_START)}s`')

@bot.hybrid_command(name='version')
async def version(ctx): await send(ctx, f'📦 ALOOZ HOSTING Bot **v{VERSION}** | Backend: **{backend().upper()}**')

@bot.hybrid_command(name='invite')
async def invite(ctx):
    await send(ctx, f'🔗 https://discord.com/api/oauth2/authorize?client_id={bot.user.id}&permissions=8&scope=bot%20applications.commands')

@bot.hybrid_command(name='serverinfo')
async def serverinfo(ctx):
    s = host_stats()
    e = discord.Embed(title='🖥️ ALOOZ HOSTING • Server', color=discord.Color.blurple())
    e.add_field(name='CPU', value=f'{s["cpu"]} cores')
    e.add_field(name='RAM', value=f'{s["ram_total"]} MB')
    e.add_field(name='Disk', value=f'{s["disk_total"]} GB')
    e.add_field(name='Backend', value=backend().upper())
    e.add_field(name='KVM', value='✅' if kvm_available() else '❌')
    e.add_field(name='Platform', value=platform.platform()[:100], inline=False)
    e.add_field(name='IP', value=f'`{SERVER_IP}`')
    e.set_footer(text='SKPHDGAMER')
    await ctx.reply(embed=e, mention_author=False)

@bot.hybrid_command(name='ip')
async def ip_cmd(ctx): await send(ctx, f'🌐 Server IP: `{SERVER_IP}`')

# ==================== FUN ====================
@bot.hybrid_command(name='coinflip')
async def coinflip(ctx): await send(ctx, f'🪙 **{random.choice(["Heads","Tails"])}**')

@bot.hybrid_command(name='dice')
async def dice(ctx, sides: int = 6):
    if sides < 2: return await send(ctx, 'Sides >= 2.')
    await send(ctx, f'🎲 **{random.randint(1,sides)}** (1-{sides})')

@bot.hybrid_command(name='random')
async def random_cmd(ctx, low: int = 1, high: int = 100):
    if low >= high: return await send(ctx, 'Low < high.')
    await send(ctx, f'🔢 **{random.randint(low,high)}**')

@bot.hybrid_command(name='quote')
async def quote(ctx):
    await send(ctx, '💬 ' + random.choice([
        "The cloud is someone else's computer. — ALOOZ",
        "Have you tried turning it off and on? — Every admin",
        "It works on my machine. — Every dev",
        "No place like 127.0.0.1. — ALOOZ",
    ]))

@bot.hybrid_command(name='8ball')
async def eightball(ctx, *, question: str):
    answers = ['Yes ✅','No ❌','Maybe 🤔','Definitely!','Not now','Ask later','Absolutely','Very unlikely','Of course','Never']
    await send(ctx, f'🎱 Q: {question}\nA: **{random.choice(answers)}**')

@bot.hybrid_command(name='choose')
async def choose(ctx, *, options: str):
    opts = [o.strip() for o in options.split('|') if o.strip()]
    if len(opts) < 2: return await send(ctx, 'Use `option1 | option2 | ...`')
    await send(ctx, f'🤔 I choose: **{random.choice(opts)}**')

# ==================== DEPLOY ====================
@bot.hybrid_command(name='deploy')
@require_admin()
@app_commands.describe(member='VPS customer', ram_mb='RAM in MB', cpu='CPU cores',
                       disk_gb='Disk in GB', image='ubuntu:22.04 / ubuntu:24.04 / debian:12')
async def deploy(ctx, member: discord.Member, ram_mb: int, cpu: float, disk_gb: int, image: str = 'ubuntu:22.04'):
    if member.bot: return await send(ctx, 'Bots cannot receive VPS.')
    if not (128<=ram_mb<=262144 and 0.1<=cpu<=128 and 1<=disk_gb<=10000):
        return await send(ctx, 'RAM 128-262144 MB, CPU 0.1-128, disk 1-10000 GB.')
    if image not in ('ubuntu:22.04','ubuntu:24.04','debian:12'):
        return await send(ctx, 'Supported: ubuntu:22.04, ubuntu:24.04, debian:12')
    if not docker_ok() and not kvm_available(): return await send(ctx, 'No backend available.')
    n = q('SELECT COUNT(*) n FROM vps WHERE owner_id=?', (member.id,), one=True)['n']
    if n >= MAX_VPS_PER_USER: return await send(ctx, f'{member.mention} has {n}/{MAX_VPS_PER_USER}.')
    msg = await ctx.reply(f'⏳ Creating **{backend().upper()}** VPS (few minutes)...', mention_author=False)
    try:
        row = await asyncio.to_thread(vps_create, member.id, ram_mb, cpu, disk_gb, image)
        log_action('deploy', ctx.author.id, row['name'])
        sshx = None
        if row['backend']=='docker' and row['ssh_port']:
            await msg.edit(content='🔗 Generating SSHX Web Terminal...')
            await asyncio.sleep(8)
            sshx = await asyncio.to_thread(get_sshx_link, row['ssh_port'], row['password'])
        stats_text = None
        if row['backend']=='docker' and vps_status(row)=='running':
            stats_text = await asyncio.to_thread(get_stats, row['container'])
        emb = embed_vps(row, True, sshx, stats_text)
        try: await member.send('🎉 VPS ready!', embed=emb)
        except discord.Forbidden: pass
        await msg.edit(content=f'✅ Deployed for {member.mention} (backend: {row["backend"]}).', embed=emb)
    except Exception as ex:
        log.exception('Deploy failed')
        await msg.edit(content=f'❌ `{str(ex)[:700]}`')

# ==================== USER VPS ====================
@bot.hybrid_command(name='myvps')
async def myvps(ctx):
    rows = q('SELECT * FROM vps WHERE owner_id=? ORDER BY id', (ctx.author.id,))
    if not rows: return await send(ctx, 'No VPS.')
    await ctx.reply(embeds=[embed_vps(r) for r in rows[:10]], mention_author=False)

@bot.hybrid_command(name='vps')
async def vps_info(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    await ctx.reply(embed=embed_vps(r), mention_author=False)

# ==================== SSHX (RESTORED) ====================
@bot.hybrid_command(name='ssh')
async def ssh_info(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    if r['backend'] != 'docker':
        return await send(ctx, 'SSHX web terminal is only for Docker backend. Use SSH to VM IP for KVM.')
    if vps_status(r) != 'running': return await send(ctx, 'VPS is not running.')
    msg = await ctx.reply('🔗 Generating SSHX Web Terminal Link (10-30s)...', mention_author=False)
    sshx = await asyncio.to_thread(get_sshx_link, r['ssh_port'], r['password'])
    emb = embed_vps(r, True, sshx)
    await msg.edit(content=None, embed=emb)
    if not sshx:
        await msg.edit(content='⚠️ SSHX generation failed. Try `!resshx` again in a few seconds.')

@bot.hybrid_command(name='resshx')
async def resshx(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    if r['backend'] != 'docker':
        return await send(ctx, 'SSHX only for Docker backend.')
    if vps_status(r) != 'running': return await send(ctx, 'VPS is not running.')
    msg = await ctx.reply('🔄 Creating fresh SSHX link...', mention_author=False)
    sshx = await asyncio.to_thread(get_sshx_link, r['ssh_port'], r['password'])
    if sshx: await msg.edit(content=f'🖥️ **SSHX Web Terminal Link**\n{sshx}')
    else: await msg.edit(content='❌ Failed. Is the VPS ready? Try again.')

@bot.hybrid_command(name='info')
async def info_cmd(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    created = time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(r['created']))
    expires = time.strftime('%Y-%m-%d', time.localtime(r['expires'])) if r['expires'] else 'Never'
    e = discord.Embed(title=f'📋 VPS #{vps_id}', color=discord.Color.blurple())
    e.add_field(name='Name', value=r['name'], inline=False)
    e.add_field(name='Backend', value=r['backend'].upper())
    e.add_field(name='Owner', value=f'<@{r["owner_id"]}>')
    e.add_field(name='OS', value=r['image'])
    e.add_field(name='RAM', value=f'{r["ram_mb"]} MB')
    e.add_field(name='CPU', value=f'{r["cpu"]}')
    e.add_field(name='Disk', value=f'{r["disk_gb"]} GB')
    e.add_field(name='IP', value=r['ip'] or 'n/a')
    e.add_field(name='Port', value=str(r['ssh_port']) if r['ssh_port'] else '22')
    e.add_field(name='Suspended', value='Yes' if r['suspended'] else 'No')
    e.add_field(name='Locked', value='Yes' if r['locked'] else 'No')
    e.add_field(name='Autostart', value='Yes' if r['autostart'] else 'No')
    e.add_field(name='Created', value=created)
    e.add_field(name='Expires', value=expires)
    e.add_field(name='Bandwidth', value=f'{r["bandwidth_gb"]:.2f} GB')
    if r['label']: e.add_field(name='Label', value=r['label'], inline=False)
    if r['notes']: e.add_field(name='Notes', value=r['notes'][:500], inline=False)
    await ctx.reply(embed=e, mention_author=False)

@bot.hybrid_command(name='stats')
async def stats_cmd(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    st = vps_status(r)
    if st != 'running': return await send(ctx, f'VPS not running (status: {st}).')
    if r['backend']=='docker':
        out = await asyncio.to_thread(get_stats, r['container'])
        await send(ctx, f'📊 VPS #{vps_id}: `{out}`')
    else:
        try:
            info = await asyncio.to_thread(run_sudo, 'virsh','dominfo',r['vm_name'], timeout=15)
            await send(ctx, f'```\n{info[:1500]}\n```')
        except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='logs')
async def logs_cmd(ctx, vps_id: int, lines: int = 30):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    try:
        if r['backend']=='docker':
            out = await asyncio.to_thread(run,'docker','logs','--tail',str(min(lines,100)),r['container'],timeout=20)
        else:
            out = await asyncio.to_thread(run_sudo,'virsh','console',r['vm_name'],'--dump', timeout=20, check=False)
        await send(ctx, f'```\n{(out or "(no logs)")[-1800:]}\n```')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='myusage')
async def myusage(ctx):
    rows = q('SELECT * FROM vps WHERE owner_id=?', (ctx.author.id,))
    if not rows: return await send(ctx, 'No VPS.')
    ram = sum(r['ram_mb'] for r in rows); cpu = sum(r['cpu'] for r in rows); disk = sum(r['disk_gb'] for r in rows)
    await send(ctx, f'📊 ({len(rows)} VPS)\nRAM: `{ram} MB` | CPU: `{cpu}` | Disk: `{disk} GB`')

@bot.hybrid_command(name='limitable')
async def limitable(ctx):
    rows = q('SELECT * FROM vps WHERE owner_id=?', (ctx.author.id,))
    await send(ctx, f'📈 **{len(rows)}/{MAX_VPS_PER_USER}** VPS')

# ==================== POWER ====================
async def power(ctx, vps_id, action):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    if r['suspended'] and not admin(ctx.author.id): return await send(ctx, 'VPS suspended.')
    if r['locked'] and not admin(ctx.author.id): return await send(ctx, 'VPS locked.')
    try:
        if r['backend']=='docker':
            if action in ('stop','restart'):
                await asyncio.to_thread(run,'docker',action,'-t','10',r['container'],timeout=60)
            else:
                await asyncio.to_thread(run,'docker','start',r['container'],timeout=60)
        else:
            verb = {'start':'start','stop':'shutdown','restart':'reboot'}[action]
            await asyncio.to_thread(run_sudo,'virsh',verb,r['vm_name'],timeout=120)
        log_action(action, ctx.author.id, r['name'])
        await send(ctx, f'✅ VPS #{vps_id}: {action}')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='start')
async def start(ctx, vps_id: int): await power(ctx, vps_id, 'start')

@bot.hybrid_command(name='stop')
async def stop(ctx, vps_id: int): await power(ctx, vps_id, 'stop')

@bot.hybrid_command(name='restart')
async def restart(ctx, vps_id: int): await power(ctx, vps_id, 'restart')

@bot.hybrid_command(name='reboot')
async def reboot(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    try:
        if r['backend']=='kvm':
            await asyncio.to_thread(run_sudo,'virsh','reboot',r['vm_name'], timeout=60)
        else:
            await asyncio.to_thread(run,'docker','restart','-t','10',r['container'],timeout=60)
        await send(ctx, f'🔄 VPS #{vps_id} rebooted.')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

# ==================== PASSWORD ====================
@bot.hybrid_command(name='password')
async def reset_password(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    if vps_status(r) != 'running': return await send(ctx, 'Start VPS first.')
    pw = password()
    try:
        if r['backend']=='docker':
            await asyncio.to_thread(run,'docker','exec',r['container'],'bash','-lc',f'echo "root:{pw}" | chpasswd',timeout=30)
        else:
            await send(ctx, '⚠️ KVM password change requires guest agent. Use console.')
            return
        q('UPDATE vps SET password=? WHERE id=?', (pw, vps_id))
        log_action('password', ctx.author.id, r['name'])
        await send(ctx, f'🔐 New password for #{vps_id}: ||{pw}||')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

# ==================== ADMIN ====================
@bot.hybrid_command(name='listall')
@require_admin()
async def listall(ctx):
    rows = q('SELECT * FROM vps ORDER BY id')
    if not rows: return await send(ctx, 'No VPS.')
    lines = []
    for r in rows:
        st = vps_status(r)
        icon = '🟢' if st=='running' else ('🔒' if r['locked'] else ('⛔' if r['suspended'] else '🔴'))
        addr = f'{r["ip"]}:22' if r['backend']=='kvm' else f'{SERVER_IP}:{r["ssh_port"]}'
        lines.append(f'{icon} **#{r["id"]}** <@{r["owner_id"]}> • {r["ram_mb"]}MB/{r["cpu"]}C/{r["disk_gb"]}GB • {addr}')
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='delete')
@require_admin()
async def delete(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    await send(ctx, f'⚠️ Reply `CONFIRM` in 30s to delete VPS #{vps_id}.')
    def check(m): return m.author.id==ctx.author.id and m.channel.id==ctx.channel.id and m.content.strip().upper()=='CONFIRM'
    try: await bot.wait_for('message', check=check, timeout=30)
    except asyncio.TimeoutError: return await send(ctx, 'Cancelled.')
    try:
        if r['backend']=='docker':
            await asyncio.to_thread(run,'docker','rm','-f',r['container'],timeout=60, check=False)
        else:
            await asyncio.to_thread(run_sudo,'virsh','destroy',r['vm_name'], timeout=60, check=False)
            await asyncio.to_thread(run_sudo,'virsh','undefine',r['vm_name'],'--remove-all-storage', timeout=120, check=False)
        q('DELETE FROM vps WHERE id=?', (vps_id,))
        log_action('delete', ctx.author.id, r['name'])
        await send(ctx, f'🗑️ VPS #{vps_id} deleted.')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='suspend')
@require_admin()
async def suspend(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    try:
        if r['backend']=='docker': await asyncio.to_thread(run,'docker','stop','-t','10',r['container'],timeout=60)
        else: await asyncio.to_thread(run_sudo,'virsh','destroy',r['vm_name'], timeout=60)
        q('UPDATE vps SET suspended=1 WHERE id=?', (vps_id,))
        log_action('suspend', ctx.author.id, r['name'])
        await send(ctx, f'⛔ #{vps_id} suspended.')
    except Exception as ex: await send(ctx, str(ex)[:500])

@bot.hybrid_command(name='unsuspend')
@require_admin()
async def unsuspend(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    try:
        if r['backend']=='docker': await asyncio.to_thread(run,'docker','start',r['container'],timeout=60)
        else: await asyncio.to_thread(run_sudo,'virsh','start',r['vm_name'], timeout=60)
        q('UPDATE vps SET suspended=0 WHERE id=?', (vps_id,))
        log_action('unsuspend', ctx.author.id, r['name'])
        await send(ctx, f'✅ #{vps_id} unsuspended.')
    except Exception as ex: await send(ctx, str(ex)[:500])

@bot.hybrid_command(name='lockvps')
@require_admin()
async def lockvps(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    q('UPDATE vps SET locked=1 WHERE id=?', (vps_id,))
    await send(ctx, f'🔒 #{vps_id} locked.')

@bot.hybrid_command(name='unlockvps')
@require_admin()
async def unlockvps(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    q('UPDATE vps SET locked=0 WHERE id=?', (vps_id,))
    await send(ctx, f'🔓 #{vps_id} unlocked.')

@bot.hybrid_command(name='resize')
@require_admin()
async def resize(ctx, vps_id: int, ram_mb: int, cpu: float):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    if not (128<=ram_mb<=262144 and 0.1<=cpu<=128): return await send(ctx, 'Out of range.')
    try:
        if r['backend']=='docker':
            await asyncio.to_thread(run,'docker','update','--memory',f'{ram_mb}m','--memory-swap',f'{ram_mb}m','--cpus',str(cpu),r['container'])
        else:
            await asyncio.to_thread(run_sudo,'virsh','setmem',r['vm_name'], f'{ram_mb}M','--live','--config', timeout=30, check=False)
            await asyncio.to_thread(run_sudo,'virsh','setvcpus',r['vm_name'], str(max(1,int(round(cpu)))),'--live','--config', timeout=30, check=False)
        q('UPDATE vps SET ram_mb=?,cpu=? WHERE id=?', (ram_mb, cpu, vps_id))
        log_action('resize', ctx.author.id, r['name'])
        await send(ctx, f'✅ #{vps_id} resized: {ram_mb} MB, {cpu} CPU.')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='exec')
@require_admin()
async def exec_cmd(ctx, vps_id: int, *, command: str):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    if r['backend']!='docker': return await send(ctx, '`exec` only for docker backend.')
    try:
        out = await asyncio.to_thread(run,'docker','exec',r['container'],'bash','-lc',command,timeout=60)
        await send(ctx, f'```\n{(out or "(no output)")[-1800:]}\n```')
    except Exception as ex: await send(ctx, f'❌ `{str(ex)[:500]}`')

# FIXED: internal rebuild so changeos/reinstall don't double-confirm
async def _do_rebuild(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    try:
        if r['backend']=='docker':
            await asyncio.to_thread(run,'docker','rm','-f',r['container'],timeout=60, check=False)
            pw = password()
            await asyncio.to_thread(docker_create, r['container'], r['image'], r['ram_mb'], r['cpu'], r['disk_gb'], r['ssh_port'], pw)
            q('UPDATE vps SET password=? WHERE id=?', (pw, vps_id))
        else:
            await asyncio.to_thread(run_sudo,'virsh','destroy',r['vm_name'], timeout=60, check=False)
            await asyncio.to_thread(run_sudo,'virsh','undefine',r['vm_name'],'--remove-all-storage', timeout=120, check=False)
            pw = password()
            await asyncio.to_thread(kvm_create, r['name'], r['ram_mb'], r['cpu'], r['disk_gb'], r['image'], pw, r['ip'])
            q('UPDATE vps SET password=? WHERE id=?', (pw, vps_id))
        log_action('rebuild', ctx.author.id, r['name'])
        await send(ctx, f'♻️ #{vps_id} rebuilt. PW: ||{pw}||')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='rebuild')
@require_admin()
async def rebuild(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    await send(ctx, f'⚠️ Reply `CONFIRM` to rebuild VPS #{vps_id}.')
    def check(m): return m.author.id==ctx.author.id and m.channel.id==ctx.channel.id and m.content.strip().upper()=='CONFIRM'
    try: await bot.wait_for('message', check=check, timeout=30)
    except asyncio.TimeoutError: return await send(ctx, 'Cancelled.')
    await _do_rebuild(ctx, vps_id)

@bot.hybrid_command(name='vpsbyuser')
@require_admin()
async def vpsbyuser(ctx, member: discord.Member):
    rows = q('SELECT * FROM vps WHERE owner_id=? ORDER BY id', (member.id,))
    if not rows: return await send(ctx, f'{member.mention} no VPS.')
    lines = [f"**#{r['id']}** • {r['ram_mb']}MB/{r['cpu']}CPU • {r['backend']} • {vps_status(r)}" for r in rows]
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='finduser')
@require_admin()
async def finduser(ctx, member: discord.Member):
    rows = q('SELECT * FROM vps WHERE owner_id=?', (member.id,))
    if not rows: return await send(ctx, f'{member.mention} no VPS.')
    await ctx.reply(embeds=[embed_vps(r) for r in rows[:10]], mention_author=False)

@bot.hybrid_command(name='bulkstop')
@require_admin()
async def bulkstop(ctx):
    rows = q('SELECT * FROM vps')
    count = 0
    for r in rows:
        try:
            if r['backend']=='docker': await asyncio.to_thread(run,'docker','stop','-t','5',r['container'],timeout=30)
            else: await asyncio.to_thread(run_sudo,'virsh','destroy',r['vm_name'], timeout=30, check=False)
            count += 1
        except Exception: pass
    await send(ctx, f'⏹️ Stopped **{count}/{len(rows)}**')

@bot.hybrid_command(name='bulkstart')
@require_admin()
async def bulkstart(ctx):
    rows = q('SELECT * FROM vps WHERE suspended=0 AND locked=0')
    count = 0
    for r in rows:
        try:
            if r['backend']=='docker': await asyncio.to_thread(run,'docker','start',r['container'],timeout=30)
            else: await asyncio.to_thread(run_sudo,'virsh','start',r['vm_name'], timeout=30, check=False)
            count += 1
        except Exception: pass
    await send(ctx, f'▶️ Started **{count}/{len(rows)}**')

@bot.hybrid_command(name='broadcast')
@require_admin()
async def broadcast(ctx, *, message: str):
    rows = q('SELECT DISTINCT owner_id FROM vps')
    sent = 0
    for r in rows:
        try:
            u = await bot.fetch_user(r['owner_id'])
            await u.send(f'📢 **ALOOZ HOSTING**\n{message}')
            sent += 1
        except Exception: pass
    await send(ctx, f'📢 Sent **{sent}/{len(rows)}**')

@bot.hybrid_command(name='node')
@require_admin()
async def node(ctx):
    s = host_stats()
    t = q('SELECT COUNT(*) n,COALESCE(SUM(ram_mb),0) ram,COALESCE(SUM(cpu),0) cpu,COALESCE(SUM(disk_gb),0) disk FROM vps', one=True)
    e = discord.Embed(title='ALOOZ HOSTING • Node', color=discord.Color.blurple())
    e.add_field(name='CPU', value=f"{s['cpu']} cores\nLoad: {s['load'][0]:.2f}")
    e.add_field(name='RAM', value=f"{s['ram_total']-s['ram_free']}/{s['ram_total']} MB")
    e.add_field(name='Disk', value=f"{s['disk_total']-s['disk_free']}/{s['disk_total']} GB")
    e.add_field(name='VPS', value=f"{t['n']} | {t['ram']} MB | {t['cpu']} CPU | {t['disk']} GB", inline=False)
    e.add_field(name='Backend', value=f"{backend().upper()} (KVM={'✅' if kvm_available() else '❌'})")
    e.add_field(name='Docker', value='🟢' if docker_ok() else '🔴')
    await ctx.reply(embed=e, mention_author=False)

@bot.hybrid_command(name='dbstats')
@require_owner()
async def dbstats(ctx):
    v = q('SELECT COUNT(*) n FROM vps', one=True)['n']
    a = q('SELECT COUNT(*) n FROM admins', one=True)['n']
    l = q('SELECT COUNT(*) n FROM logs', one=True)['n']
    s = q('SELECT COUNT(*) n FROM snapshots', one=True)['n']
    sz = DB_FILE.stat().st_size/1024 if DB_FILE.exists() else 0
    await send(ctx, f'🗄️ VPS:`{v}` Admins:`{a}` Logs:`{l}` Snapshots:`{s}` Size:`{sz:.1f}KB`')

@bot.hybrid_command(name='logsdb')
@require_admin()
async def logsdb(ctx, limit: int = 15):
    rows = q('SELECT * FROM logs ORDER BY id DESC LIMIT ?', (min(limit,50),))
    if not rows: return await send(ctx, 'No logs.')
    lines = [f"`{time.strftime('%m-%d %H:%M', time.localtime(r['ts']))}` **{r['action']}** by <@{r['actor']}> → {r['target']}" for r in rows]
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='backup')
@require_admin()
async def backup(ctx):
    try:
        data = {'vps': [dict(r) for r in q('SELECT * FROM vps')],
                'admins': [dict(r) for r in q('SELECT * FROM admins')],
                'ts': int(time.time())}
        f = BASE / f'backup_{int(time.time())}.json'
        f.write_text(json.dumps(data, indent=2))
        await send(ctx, f'💾 `{f.name}`')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='restore')
@require_admin()
async def restore(ctx, filename: str):
    f = BASE / filename
    if not f.exists(): return await send(ctx, 'File not found.')
    try:
        data = json.loads(f.read_text())
        for v in data.get('vps', []):
            q('INSERT OR REPLACE INTO vps(id,owner_id,name,backend,container,ram_mb,cpu,disk_gb,ssh_port,password,image,created,label) '
              'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
              (v['id'],v['owner_id'],v['name'],v['backend'],v.get('container'),v['ram_mb'],v['cpu'],v['disk_gb'],
               v.get('ssh_port'),v['password'],v['image'],v['created'],v.get('label','')))
        await send(ctx, f'✅ Restored from `{filename}` (DB only).')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

# ==================== NEW VPS MANAGEMENT ====================
@bot.hybrid_command(name='iplist')
@require_admin()
async def iplist(ctx):
    rows = q('SELECT id,name,ip,ssh_port,owner_id,backend FROM vps ORDER BY id')
    if not rows: return await send(ctx, 'No VPS.')
    lines = []
    for r in rows:
        addr = f'{r["ip"]}:22' if r['backend']=='kvm' else f'{SERVER_IP}:{r["ssh_port"]}'
        lines.append(f'**#{r["id"]}** `{addr}` <@{r["owner_id"]}> ({r["backend"]})')
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='vpshealth')
@require_admin()
async def vpshealth(ctx, vps_id: int = 0):
    if vps_id:
        r = get_vps(vps_id)
        if not r: return await send(ctx, 'Not found.')
        rows = [r]
    else:
        rows = q('SELECT * FROM vps ORDER BY id')
    lines = []
    for r in rows:
        st = vps_status(r)
        icon = '✅' if st=='running' else '❌'
        lines.append(f'{icon} **#{r["id"]}** {r["name"]} — {st} — RAM {r["ram_mb"]}MB')
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='expiry')
async def expiry(ctx, vps_id: int, days: int = 0):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    if not admin(ctx.author.id) and days != 0:
        return await send(ctx, 'Only admins can set expiry.')
    if days:
        exp = int(time.time()) + days*86400
        q('UPDATE vps SET expires=? WHERE id=?', (exp, vps_id))
        return await send(ctx, f'📅 Expiry set to {time.strftime("%Y-%m-%d", time.localtime(exp))}')
    if not r['expires']: return await send(ctx, 'No expiry set (never).')
    days_left = (r['expires'] - int(time.time())) // 86400
    await send(ctx, f'📅 Expires {time.strftime("%Y-%m-%d", time.localtime(r["expires"]))} ({days_left} days left)')

@bot.hybrid_command(name='renew')
async def renew(ctx, vps_id: int, days: int = 30):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    base = r['expires'] if r['expires'] and r['expires'] > int(time.time()) else int(time.time())
    new_exp = base + days*86400
    q('UPDATE vps SET expires=? WHERE id=?', (new_exp, vps_id))
    await send(ctx, f'🔄 #{vps_id} renewed to {time.strftime("%Y-%m-%d", time.localtime(new_exp))}')

@bot.hybrid_command(name='autostart')
async def autostart(ctx, vps_id: int, enabled: int = 1):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    q('UPDATE vps SET autostart=? WHERE id=?', (1 if enabled else 0, vps_id))
    if r['backend']=='kvm':
        if enabled:
            await asyncio.to_thread(run_sudo,'virsh','autostart',r['vm_name'], timeout=15, check=False)
        else:
            await asyncio.to_thread(run_sudo,'virsh','autostart','--disable',r['vm_name'], timeout=15, check=False)
    await send(ctx, f'⚙️ #{vps_id} autostart={"ON" if enabled else "OFF"}')

@bot.hybrid_command(name='clone')
@require_admin()
async def clone(ctx, vps_id: int, member: discord.Member):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    n = q('SELECT COUNT(*) n FROM vps WHERE owner_id=?', (member.id,), one=True)['n']
    if n >= MAX_VPS_PER_USER: return await send(ctx, f'{member.mention} at limit.')
    try:
        new_row = await asyncio.to_thread(vps_create, member.id, r['ram_mb'], r['cpu'], r['disk_gb'], r['image'], f'clone-of-{r["id"]}')
        await send(ctx, f'✅ Cloned #{vps_id} → #{new_row["id"]} for {member.mention}')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='migrate-node')
@require_admin()
async def migrate_node(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    await send(ctx, f'⚠️ Reply `CONFIRM` to migrate container/VM #{vps_id} on this node.')
    def check(m): return m.author.id==ctx.author.id and m.channel.id==ctx.channel.id and m.content.strip().upper()=='CONFIRM'
    try: await bot.wait_for('message', check=check, timeout=30)
    except asyncio.TimeoutError: return await send(ctx, 'Cancelled.')
    try:
        if r['backend']=='docker':
            await asyncio.to_thread(run,'docker','rm','-f',r['container'],timeout=60, check=False)
            await asyncio.to_thread(docker_create, r['container'], r['image'], r['ram_mb'], r['cpu'], r['disk_gb'], r['ssh_port'], r['password'])
        else:
            await asyncio.to_thread(run_sudo,'virsh','destroy',r['vm_name'], timeout=60, check=False)
            await asyncio.to_thread(run_sudo,'virsh','undefine',r['vm_name'],'--keep-nvram', timeout=60, check=False)
            await asyncio.to_thread(kvm_create, r['name'], r['ram_mb'], r['cpu'], r['disk_gb'], r['image'], r['password'], r['ip'])
        await send(ctx, f'♻️ #{vps_id} migrated on this node.')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='reinstall')
@require_admin()
async def reinstall(ctx, vps_id: int):
    # FIXED: single confirmation, no double prompt
    await rebuild(ctx, vps_id)

@bot.hybrid_command(name='changeos')
@require_admin()
async def changeos(ctx, vps_id: int, image: str):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    if image not in ('ubuntu:22.04','ubuntu:24.04','debian:12'):
        return await send(ctx, 'Supported: ubuntu:22.04, ubuntu:24.04, debian:12')
    await send(ctx, f'⚠️ Reply `CONFIRM` to change OS of #{vps_id} to {image} (DATA LOST).')
    def check(m): return m.author.id==ctx.author.id and m.channel.id==ctx.channel.id and m.content.strip().upper()=='CONFIRM'
    try: await bot.wait_for('message', check=check, timeout=30)
    except asyncio.TimeoutError: return await send(ctx, 'Cancelled.')
    try:
        q('UPDATE vps SET image=? WHERE id=?', (image, vps_id))
        # FIXED: call internal rebuild, not the command (no double confirm)
        await _do_rebuild(ctx, vps_id)
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='bandwidth')
async def bandwidth(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    try:
        if r['backend']=='docker':
            out = await asyncio.to_thread(run,'docker','stats','--no-stream','--format','{{.NetIO}}', r['container'], timeout=20)
            await send(ctx, f'📶 #{vps_id} Net I/O: `{out}`')
        else:
            out = await asyncio.to_thread(run_sudo,'virsh','domifstat', r['vm_name'], 'vnet0', timeout=15, check=False)
            await send(ctx, f'📶 #{vps_id} Net stats:\n```\n{out[:1500]}\n```')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='vnc')
@require_admin()
async def vnc(ctx, vps_id: int):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    if r['backend']!='kvm': return await send(ctx, 'VNC only for KVM VPS.')
    try:
        info = await asyncio.to_thread(run_sudo,'virsh','vncdisplay', r['vm_name'], timeout=15)
        await send(ctx, f'🖥️ VNC for #{vps_id}: `{SERVER_IP}{info}` (use any VNC client)')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='snapshot')
@require_admin()
async def snapshot(ctx, vps_id: int, name: str = ''):
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    snap_name = name or f'snap-{int(time.time())}'
    try:
        if r['backend']=='docker':
            img = f'alooz-snap-{vps_id}-{int(time.time())}'
            await asyncio.to_thread(run,'docker','commit',r['container'],img,timeout=120)
            q('INSERT INTO snapshots(vps_id,name,path,created) VALUES(?,?,?,?)', (vps_id, snap_name, img, int(time.time())))
            await send(ctx, f'📸 Snapshot: `{img}` (name: `{snap_name}`)')
        else:
            await asyncio.to_thread(run_sudo,'virsh','snapshot-create-as',r['vm_name'], snap_name, timeout=60)
            q('INSERT INTO snapshots(vps_id,name,path,created) VALUES(?,?,?,?)', (vps_id, snap_name, r['vm_name'], int(time.time())))
            await send(ctx, f'📸 VM snapshot: `{snap_name}`')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')

@bot.hybrid_command(name='restore-snap')
@require_admin()
async def restore_snap(ctx, vps_id: int, snap_id: int = 0):
    """FIXED: actually restores when snap_id provided; lists otherwise."""
    r = get_vps(vps_id)
    if not r: return await send(ctx, 'Not found.')
    if snap_id:
        s = q('SELECT * FROM snapshots WHERE id=? AND vps_id=?', (snap_id, vps_id), True)
        if not s: return await send(ctx, 'Snapshot not found.')
        try:
            if r['backend']=='docker':
                # docker commit snapshot → create new container from it
                await asyncio.to_thread(run,'docker','rm','-f',r['container'],timeout=60, check=False)
                await asyncio.to_thread(run,'docker','run','-d','--name',r['container'],'--hostname',r['container'],
                    '--restart','unless-stopped',
                    '--memory',f'{r["ram_mb"]}m','--memory-swap',f'{r["ram_mb"]}m',
                    '--cpus',str(r['cpu']),'--pids-limit','2048',
                    '--security-opt','no-new-privileges:true',
                    '--cap-drop','ALL','--cap-add','CHOWN','--cap-add','SETUID','--cap-add','SETGID',
                    '--cap-add','DAC_OVERRIDE','--cap-add','NET_BIND_SERVICE','--cap-add','SYS_CHROOT',
                    '-p',f'{r["ssh_port"]}:22','-e',f'ROOT_PASSWORD={r["password"]}',
                    '--label','alooz.vps=1','--tmpfs','/tmp:rw,noexec,nosuid,size=64m',
                    s['path'], 'bash','-lc', BOOT_DOCKER, timeout=300)
            else:
                await asyncio.to_thread(run_sudo,'virsh','snapshot-revert',r['vm_name'], s['name'], timeout=120)
            await send(ctx, f'✅ Restored snapshot `{s["name"]}` on VPS #{vps_id}.')
        except Exception as ex: await send(ctx, f'❌ {str(ex)[:500]}')
        return
    snaps = q('SELECT * FROM snapshots WHERE vps_id=? ORDER BY id DESC', (vps_id,))
    if not snaps: return await send(ctx, 'No snapshots.')
    names = '\n'.join(f"`{s['id']}` {s['name']} ({time.strftime('%Y-%m-%d %H:%M', time.localtime(s['created']))})" for s in snaps[:10])
    await send(ctx, f'📸 Snapshots for #{vps_id}:\n{names}\n\nUse `{PREFIX}restore-snap {vps_id} <snap_id>` to restore.')

@bot.hybrid_command(name='rename')
async def rename(ctx, vps_id: int, *, label: str):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    q('UPDATE vps SET label=? WHERE id=?', (label[:80], vps_id))
    await send(ctx, f'✅ #{vps_id} renamed to **{label[:80]}**')

@bot.hybrid_command(name='label')
async def label(ctx, vps_id: int, *, label: str):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    q('UPDATE vps SET label=? WHERE id=?', (label[:80], vps_id))
    await send(ctx, f'🏷️ #{vps_id} labeled: **{label[:80]}**')

@bot.hybrid_command(name='note')
async def note(ctx, vps_id: int, *, text: str):
    r = get_vps(vps_id)
    if not r or not permitted(ctx.author.id, r): return await send(ctx, 'Not found/denied.')
    q('UPDATE vps SET notes=? WHERE id=?', (text[:2000], vps_id))
    await send(ctx, f'📝 Note saved for #{vps_id}')

@bot.hybrid_command(name='diskusage')
@require_admin()
async def diskusage(ctx):
    try:
        out = await asyncio.to_thread(run,'du','-sh',str(DB_FILE.parent),timeout=20)
        await send(ctx, f'💿 Bot dir: `{out}`')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='top')
@require_admin()
async def top_cmd(ctx):
    try:
        out = await asyncio.to_thread(run,'sh','-c','ps aux --sort=-%cpu | head -n 8',timeout=15)
        await send(ctx, f'```\n{out[:1800]}\n```')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

@bot.hybrid_command(name='portcheck')
@require_admin()
async def portcheck(ctx, port: int):
    if not (1 <= port <= 65535): return await send(ctx, 'Port 1-65535.')
    s = socket.socket()
    try:
        s.bind(('0.0.0.0', port)); s.close(); await send(ctx, f'✅ Port `{port}` free')
    except OSError:
        await send(ctx, f'❌ Port `{port}` in use')

@bot.hybrid_command(name='refreship')
@require_admin()
async def refreship(ctx):
    try:
        out = await asyncio.to_thread(run,'sh','-c',"curl -s ifconfig.me || curl -s icanhazip.com",timeout=20)
        await send(ctx, f'🌐 Public IP: `{out.strip()}`')
    except Exception as ex: await send(ctx, f'❌ {str(ex)[:400]}')

# ==================== GUILD WHITELIST ====================
@bot.hybrid_command(name='guildlist')
@require_owner()
async def guildlist(ctx):
    env_ids = sorted(ALLOWED_GUILDS)
    db_ids = [r['guild_id'] for r in q('SELECT guild_id FROM guilds ORDER BY created')]
    lines = [f'**Strict mode:** {"ON" if STRICT_GUILD else "OFF"}']
    lines.append(f'**Env whitelist:** ' + (', '.join(f'`{g}`' for g in env_ids) if env_ids else '(all — open)'))
    lines.append(f'**Runtime whitelist (DB):** ' + (', '.join(f'`{g}`' for g in db_ids) if db_ids else '(none)'))
    lines.append('')
    lines.append('**Currently in guilds:**')
    for g in bot.guilds:
        ok = '✅' if allowed_guild(g.id) else '❌ (leaving soon)'
        lines.append(f'{ok} `{g.id}` — {g.name}')
    await send(ctx, '\n'.join(lines)[:3900])

@bot.hybrid_command(name='setguild')
@require_owner()
async def setguild(ctx, guild_id: str):
    try: gid = int(guild_id)
    except ValueError: return await send(ctx, 'Guild ID must be numeric.')
    q('INSERT OR REPLACE INTO guilds(guild_id, added_by, created) VALUES(?,?,?)',
      (gid, ctx.author.id, int(time.time())))
    ALLOWED_GUILDS.add(gid)
    save_env({'ALLOWED_GUILD_IDS':','.join(str(g) for g in sorted(ALLOWED_GUILDS))})
    await send(ctx, f'✅ Guild `{gid}` whitelisted.')

@bot.hybrid_command(name='removeguild')
@require_owner()
async def removeguild(ctx, guild_id: str):
    try: gid = int(guild_id)
    except ValueError: return await send(ctx, 'Guild ID must be numeric.')
    q('DELETE FROM guilds WHERE guild_id=?', (gid,))
    ALLOWED_GUILDS.discard(gid)
    save_env({'ALLOWED_GUILD_IDS':','.join(str(g) for g in sorted(ALLOWED_GUILDS))})
    g = bot.get_guild(gid)
    if g:
        try: await g.leave()
        except Exception: pass
    await send(ctx, f'✅ Guild `{gid}` removed & left (if joined).')

# ==================== ADMIN MGMT ====================
@bot.hybrid_command(name='adminadd')
@require_owner()
async def adminadd(ctx, member: discord.Member):
    if member.bot or owner(member.id): return await send(ctx, 'Invalid.')
    try:
        q('INSERT INTO admins(user_id,added_by,created) VALUES(?,?,?)', (member.id, ctx.author.id, int(time.time())))
        await send(ctx, f'✅ {member.mention} admin.')
    except sqlite3.IntegrityError: await send(ctx, 'Already admin.')

@bot.hybrid_command(name='adminremove')
@require_owner()
async def adminremove(ctx, member: discord.Member):
    if owner(member.id): return await send(ctx, 'Cannot remove owner.')
    existed = q('SELECT 1 FROM admins WHERE user_id=?', (member.id,), True) is not None
    q('DELETE FROM admins WHERE user_id=?', (member.id,))
    await send(ctx, '✅ Removed.' if existed else 'Not admin.')

@bot.hybrid_command(name='adminlist')
@require_admin()
async def adminlist(ctx):
    ids = [r['user_id'] for r in q('SELECT user_id FROM admins ORDER BY created')]
    await send(ctx, '**Owner:** ' + (f'<@{OWNER_ID}>' if OWNER_ID else '?') +
               '\n**Admins:** ' + (', '.join(f'<@{i}>' for i in ids) if ids else 'None'))

@bot.hybrid_command(name='ownerinfo')
@require_owner()
async def ownerinfo(ctx): await send(ctx, f'Owner ID: `{OWNER_ID}`')

@bot.hybrid_command(name='setip')
@require_owner()
async def setip(ctx, *, ip: str):
    global SERVER_IP
    SERVER_IP = ip
    q('INSERT OR REPLACE INTO settings(key,value) VALUES(?,?)', ('SERVER_IP', ip))
    save_env({'SERVER_IP': ip})
    await send(ctx, f'✅ IP: `{ip}`')

@bot.hybrid_command(name='setprefix')
@require_owner()
async def setprefix(ctx, prefix: str):
    global PREFIX
    PREFIX = prefix
    q('INSERT OR REPLACE INTO settings(key,value) VALUES(?,?)', ('PREFIX', prefix))
    save_env({'BOT_PREFIX': prefix})
    bot.command_prefix = commands.when_mentioned_or(prefix)
    await send(ctx, f'✅ Prefix: `{prefix}`')

@bot.hybrid_command(name='setmaxvps')
@require_owner()
async def setmaxvps(ctx, n: int):
    global MAX_VPS_PER_USER
    if n < 1: return await send(ctx, '>= 1.')
    MAX_VPS_PER_USER = n
    q('INSERT OR REPLACE INTO settings(key,value) VALUES(?,?)', ('MAX_VPS_PER_USER', str(n)))
    save_env({'MAX_VPS_PER_USER': str(n)})
    await send(ctx, f'✅ Max: `{n}`')

@bot.hybrid_command(name='reload')
@require_owner()
async def reload_cmd(ctx):
    await bot.tree.sync(); await send(ctx, '🔄 Slash reloaded.')

@bot.hybrid_command(name='shutdown')
@require_owner()
async def shutdown(ctx):
    await send(ctx, '🛑 Shutting down...'); await bot.close()

@bot.hybrid_command(name='purge')
@require_owner()
async def purge(ctx, limit: int = 10):
    if not ctx.channel.permissions_for(ctx.me).manage_messages: return await send(ctx, 'Missing permission.')
    await ctx.channel.purge(limit=min(limit,100))
    await send(ctx, f'🧹 Purged {limit}')

@bot.hybrid_command(name='eval')
@require_owner()
async def eval_cmd(ctx, *, code: str):
    try:
        result = eval(code, {'bot':bot,'q':q,'run':run,'os':os})
        await send(ctx, f'```\n{str(result)[:1800]}\n```')
    except Exception as ex: await send(ctx, f'❌ `{str(ex)[:500]}`')

@bot.hybrid_command(name='dbquery')
@require_owner()
async def dbquery(ctx, *, sql: str):
    try:
        rows = q(sql)
        out = '\n'.join(str(dict(r)) for r in rows[:20])
        await send(ctx, f'```\n{out[:1800] or "(empty)"}\n```')
    except Exception as ex: await send(ctx, f'❌ `{str(ex)[:500]}`')

@bot.hybrid_command(name='broadcastall')
@require_owner()
async def broadcastall(ctx, *, message: str):
    count = 0
    for guild in bot.guilds:
        for ch in guild.text_channels[:1]:
            try: await ch.send(f'📢 **ALOOZ HOSTING**\n{message}'); count += 1
            except Exception: pass
    await send(ctx, f'📢 {count} channels')

@bot.hybrid_command(name='resetall')
@require_owner()
async def resetall(ctx):
    await send(ctx, '⚠️ Reply `DELETE-ALL` to wipe DB (not VMs/containers).')
    def check(m): return m.author.id==ctx.author.id and m.content.strip()=='DELETE-ALL'
    try: await bot.wait_for('message', check=check, timeout=30)
    except asyncio.TimeoutError: return await send(ctx, 'Cancelled.')
    q('DELETE FROM vps'); q('DELETE FROM admins'); q('DELETE FROM logs'); q('DELETE FROM snapshots')
    await send(ctx, '🗑️ DB wiped.')

@bot.hybrid_command(name='botstatus')
@require_admin()
async def botstatus(ctx):
    e = discord.Embed(title='ALOOZ HOSTING • Bot Status', color=discord.Color.green())
    e.add_field(name='Discord', value='✅')
    e.add_field(name='Latency', value=f'{bot.latency*1000:.0f} ms')
    e.add_field(name='Python', value=platform.python_version())
    e.add_field(name='Backend', value=backend().upper())
    e.add_field(name='KVM', value='✅' if kvm_available() else '❌')
    e.add_field(name='Docker', value='🟢' if docker_ok() else '🔴')
    e.add_field(name='Strict guild', value='ON' if STRICT_GUILD else 'OFF')
    e.add_field(name='Guilds (allowed)', value=str(len([g for g in bot.guilds if allowed_guild(g.id)])))
    e.add_field(name='Commands', value=str(len(bot.commands)))
    await ctx.reply(embed=e, mention_author=False)

# ==================== TERMINAL MENU ====================
def show_menu():
    print(C.CLEAR + C.CYAN + C.BOLD + f"""
╔═══════════════════════════════════════════════════════════╗
║       ALOOZ HOSTING — MANAGEMENT MENU v5.3                ║
╠═══════════════════════════════════════════════════════════╣
║  1. Reset Bot Token / Owner / Guilds                      ║
║  2. Bot Logs                                              ║
║  3. Update Bot                                            ║
║  4. All Resources                                         ║
║  5. Bot Status  (backend: {backend():<6})                    ║
║  6. Uninstall Bot                                         ║
║  7. Reinstall Bot                                         ║
║  8. Exit                                                  ║
╚═══════════════════════════════════════════════════════════╝""" + C.RESET)

def menu_reset_credentials():
    global TOKEN, OWNER_ID, ALLOWED_GUILDS
    print(C.CYAN + "\n── Reset Credentials ──" + C.RESET)
    tok = input("New Token (blank=keep): ").strip()
    if tok:
        if len(tok) < 20: print(C.RED + "❌ Too short." + C.RESET); return
        TOKEN = tok
    oid_str = input("New Owner ID (blank=keep): ").strip()
    if oid_str:
        try:
            oid = int(oid_str)
            if oid <= 0: raise ValueError
            OWNER_ID = oid
        except ValueError: print(C.RED + "❌ Invalid." + C.RESET); return
    print(f"Current guild whitelist: {sorted(ALLOWED_GUILDS) or '(open — all)'}")
    g_raw = input("New guild IDs (comma sep, blank=keep, '-' = clear): ").strip()
    if g_raw == '-':
        ALLOWED_GUILDS = set()
    elif g_raw:
        ALLOWED_GUILDS = _parse_guild_ids(g_raw)
    save_env({
        'DISCORD_TOKEN':TOKEN,'OWNER_ID':str(OWNER_ID),
        'ALLOWED_GUILD_IDS':','.join(str(g) for g in sorted(ALLOWED_GUILDS)),
    })
    print(C.GREEN + "✅ Saved. Restart bot (option 7)." + C.RESET)

def menu_show_logs(lines=30):
    print(C.CYAN + f"\n── Last {lines} log lines ──" + C.RESET)
    if not LOG_FILE.exists(): print(C.YELLOW + "(no log file)" + C.RESET); return
    try:
        for line in LOG_FILE.read_text(errors='replace').splitlines()[-lines:]: print(line)
    except Exception as ex: print(C.RED + f"❌ {ex}" + C.RESET)

def menu_update_bot():
    print(C.CYAN + "\n── Update Bot ──" + C.RESET)
    try:
        if (BASE / '.git').exists() and shutil.which('git'):
            print("git pull...")
            p = subprocess.run(['git','pull'], cwd=str(BASE), capture_output=True, text=True, timeout=120)
            print(p.stdout or p.stderr)
        print("pip upgrade...")
        subprocess.run([sys.executable,'-m','pip','install','--upgrade','-r',str(BASE/'requirements.txt')], timeout=300)
        print(C.GREEN + "✅ Updated. Restart (option 7)." + C.RESET)
    except Exception as ex: print(C.RED + f"❌ {ex}" + C.RESET)

def menu_all_resources():
    print(C.CYAN + "\n── All Resources ──" + C.RESET)
    s = host_stats()
    print(f"CPU cores       : {s['cpu']}")
    print(f"Load            : {s['load'][0]:.2f} / {s['load'][1]:.2f} / {s['load'][2]:.2f}")
    print(f"RAM total/free  : {s['ram_total']} / {s['ram_free']} MB")
    print(f"Disk total/free : {s['disk_total']} / {s['disk_free']} GB")
    print(f"KVM             : {'🟢' if kvm_available() else '🔴'}")
    print(f"Docker          : {'🟢' if docker_ok() else '🔴'}")
    print(f"Backend         : {backend().upper()}")
    print(f"Host            : {platform.node()} ({platform.platform()[:80]})")
    t = q('SELECT COUNT(*) n,COALESCE(SUM(ram_mb),0) ram,COALESCE(SUM(cpu),0) cpu,COALESCE(SUM(disk_gb),0) disk FROM vps', one=True)
    print(f"VPS count       : {t['n']}")
    print(f"VPS allocated   : {t['ram']} MB | {t['cpu']} CPU | {t['disk']} GB")
    print(f"Admins          : {q('SELECT COUNT(*) n FROM admins', one=True)['n']}")
    if DB_FILE.exists(): print(f"DB size         : {DB_FILE.stat().st_size/1024:.1f} KB")

def menu_bot_status():
    print(C.CYAN + "\n── Bot Status ──" + C.RESET)
    running = bot.is_ready() and not bot.is_closed()
    print(f"Running       : {'🟢 Yes' if running else '🔴 No'}")
    print(f"Token         : {'✅' if TOKEN else '❌'}")
    print(f"Owner ID      : {OWNER_ID if OWNER_ID else '❌'}")
    print(f"Bot user      : {bot.user if running else '(n/a)'}")
    print(f"Latency       : {bot.latency*1000:.0f} ms" if running else "Latency       : N/A")
    print(f"Prefix        : {PREFIX}")
    print(f"Server IP     : {SERVER_IP}")
    print(f"Backend       : {backend().upper()} (KVM={'✅' if kvm_available() else '❌'})")
    print(f"Strict guild  : {'ON' if STRICT_GUILD else 'OFF'}")
    print(f"Guilds        : {sorted(ALLOWED_GUILDS) or '(open)'}")
    print(f"Max VPS/user  : {MAX_VPS_PER_USER}")
    print(f"Uptime        : {int(time.time()-BOT_START)}s")
    print(f"Commands      : {len(bot.commands)}")

def menu_uninstall():
    print(C.RED + "\n── Uninstall ──" + C.RESET)
    if input("Type DELETE: ").strip() != 'DELETE':
        print(C.YELLOW + "Cancelled." + C.RESET); return
    try:
        for f in [DB_FILE, LOG_FILE, ENV_FILE]:
            if f.exists(): f.unlink()
        for b in BASE.glob('backup_*.json'): b.unlink()
        print(C.GREEN + "✅ Files removed. Python code remains." + C.RESET)
    except Exception as ex: print(C.RED + f"❌ {ex}" + C.RESET)

def menu_reinstall():
    print(C.CYAN + "\n── Reinstall ──" + C.RESET)
    try:
        subprocess.run([sys.executable,'-m','pip','install','--upgrade','-r',str(BASE/'requirements.txt')], timeout=300)
        print(C.GREEN + "✅ Deps reinstalled. Restart bot manually." + C.RESET)
    except Exception as ex: print(C.RED + f"❌ {ex}" + C.RESET)

# ==================== MAIN ====================
_bot_error = None

def _run_bot_thread():
    global _bot_error
    try:
        bot.run(TOKEN, log_handler=None)
    except Exception as ex:
        _bot_error = ex
        log.exception('Bot crashed in thread')

def main():
    play_startup_animation()
    ask_credentials()
    if not TOKEN or OWNER_ID <= 0:
        print(C.RED + "❌ Missing credentials. Use menu option 1." + C.RESET); return
    threading.Thread(target=_run_bot_thread, daemon=True).start()
    time.sleep(3)
    if _bot_error:
        print(C.RED + f"❌ Bot failed to start: {_bot_error}" + C.RESET)
    while True:
        show_menu()
        ch = input(C.GREEN + "\nChoose [1-8]: " + C.RESET).strip()
        if ch == '1': menu_reset_credentials()
        elif ch == '2': menu_show_logs()
        elif ch == '3': menu_update_bot()
        elif ch == '4': menu_all_resources()
        elif ch == '5': menu_bot_status()
        elif ch == '6':
            menu_uninstall()
            if input("Continue? [y/N]: ").strip().lower() != 'y': break
        elif ch == '7': menu_reinstall()
        elif ch == '8':
            print(C.YELLOW + "Bye!" + C.RESET); break
        else: print(C.RED + "Invalid." + C.RESET)
        input(C.YELLOW + "\n[Enter]" + C.RESET)

if __name__ == '__main__':
    try: main()
    except KeyboardInterrupt:
        print(C.YELLOW + "\nInterrupted." + C.RESET)
BOTEOF
    echo "[✓] alooz_bot.py created."
else
    echo "[✓] alooz_bot.py exists."
fi

# ---------- 7. .env ----------
if [ ! -f .env ]; then
    echo ""
    echo "================================================================"
    echo "   FIRST TIME SETUP"
    echo "================================================================"
    # FIXED: validate token & owner ID
    while true; do
        read -r -p "Discord Bot Token: " INPUT_TOKEN
        if [ ${#INPUT_TOKEN} -ge 20 ]; then break; fi
        echo "[!] Token too short. Try again."
    done
    while true; do
        read -r -p "Your Discord Owner ID (numeric): " INPUT_OWNER
        if [[ "$INPUT_OWNER" =~ ^[0-9]+$ ]] && [ "$INPUT_OWNER" -gt 0 ]; then break; fi
        echo "[!] Must be a positive number. Try again."
    done
    read -r -p "Allowed Guild IDs (comma separated, blank=all): " INPUT_GUILDS
    read -r -p "Server public IP (blank=unknown): " INPUT_IP
    read -r -p "Bot prefix [default: !]: " INPUT_PREFIX
    INPUT_PREFIX=${INPUT_PREFIX:-!}
    cat > .env <<EOF
DISCORD_TOKEN=${INPUT_TOKEN}
OWNER_ID=${INPUT_OWNER}
BOT_PREFIX=${INPUT_PREFIX}
PORT_START=20000
PORT_END=20999
SERVER_IP=${INPUT_IP:-YOUR_SERVER_IP}
MAX_VPS_PER_USER=3
VPS_BACKEND=auto
VM_IP_START=10.20.0.10
ALLOWED_GUILD_IDS=${INPUT_GUILDS}
STRICT_GUILD=1
EOF
    echo "[✓] .env created."
else
    echo "[✓] .env exists."
fi

# ---------- 8. Run ----------
echo ""
echo "================================================================"
echo "   STARTING BOT"
echo "================================================================"
# shellcheck disable=SC1091
source venv/bin/activate
python3 alooz_bot.py