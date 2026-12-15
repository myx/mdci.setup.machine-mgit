#!/bin/sh

# forgejo-rst.sh — Manage Forgejo Repository-Specific Tokens (RST)
#
# Requires: curl, python3
#
# Env vars:
#   FORGEJO_URL    forgejo hostname (e.g. agit00.ndm9.xyz)             [required]
#   FORGEJO_USER   forgejo username (e.g. mdci-bot, r.volochay)        [required]
#   FORGEJO_PASS   user password (create/delete/rotate/sync)           [sensitive]
#   FORGEJO_TOKEN  admin bearer token (read-only list fallback)         [optional]
#   DATA_PATH      path to forgejo-data dir (for sync/audit/where)     [optional]
#   MMDAPP         source tree root (for where search)                 [optional]
#
# Commands:
#   forgejo-rst.sh [--user USER] list [--json]
#   forgejo-rst.sh [--user USER] audit
#   forgejo-rst.sh [--user USER] sync [--dry-run] [--prune]
#   forgejo-rst.sh [--user USER] create --repo ORG/REPO [--repo ORG2/REPO2 ...] --name NAME [--scopes SCOPES]
#   forgejo-rst.sh [--user USER] check --name NAME
#   forgejo-rst.sh [--user USER] check --token VALUE --org ORG --repo REPO
#   forgejo-rst.sh [--user USER] rotate --name NAME
#   forgejo-rst.sh [--user USER] rotate-all
#   forgejo-rst.sh [--user USER] delete --name NAME
#   forgejo-rst.sh [--user USER] where  --name NAME

set -e

# ── colors & symbols (stderr tty only) ───────────────────────────────────────
if [ -t 2 ]; then
    _R=$(printf '\033[0m')    _G=$(printf '\033[32m')   _RD=$(printf '\033[31m')
    _Y=$(printf '\033[33m')   _B=$(printf '\033[1m')    _D=$(printf '\033[2m')
    _C=$(printf '\033[36m')   _M=$(printf '\033[35m')
    _OK='✓' _ERR='✗' _WARN='⚠' _DOT='·' _ARR='→'
else
    _R='' _G='' _RD='' _Y='' _B='' _D='' _C='' _M=''
    _OK='ok' _ERR='!!' _WARN='!!' _DOT='--' _ARR='>>'
fi

log() {
    local msg="$1" level="${2:-INFO}"
    local sym color
    case "$level" in
        OK)    sym="${_OK}";   color="${_G}${_B}" ;;
        ERROR) sym="${_ERR}";  color="${_RD}${_B}" ;;
        WARN)  sym="${_WARN}"; color="${_Y}" ;;
        FAIL)  sym="${_ERR}";  color="${_RD}" ;;
        *)     sym="${_DOT}";  color="${_D}" ;;
    esac
    printf '%s%s%s  %s%s%s  %s\n' \
        "${_D}" "$(date '+%H:%M:%S')" "${_R}" \
        "${color}" "${sym}" "${_R}" \
        "${msg}" >&2
}

die() { log "$1" "ERROR"; exit 1; }

# ── global option: --user overrides FORGEJO_USER ─────────────────────────────
while [ $# -gt 0 ]; do
    case "$1" in
        --user) FORGEJO_USER="$2"; shift 2 ;;
        *)      break ;;
    esac
done

[ -n "$FORGEJO_URL" ]  || die "FORGEJO_URL is required"
[ -n "$FORGEJO_USER" ] || die "FORGEJO_USER is required (or pass --user USERNAME)"

FORGEJO_API="${FORGEJO_API:-https://${FORGEJO_URL}/api/v1}"
PY=$(command -v python3.11 || command -v python3.12 || command -v python3.13 || command -v python3 || command -v python) || die "python3 not found"

# ── helpers ───────────────────────────────────────────────────────────────────

# repos_csv: "org/repo"  or  "org1/repo1,org2/repo2"
_make_token_body() {
    RST_NAME="$1" RST_REPOS="$2" RST_SCOPES="${3:-write:repository}" \
    $PY -c "
import json, os
repos = []
for r in os.environ['RST_REPOS'].split(','):
    r = r.strip()
    if '/' in r:
        owner, name = r.split('/', 1)
        repos.append({'owner': owner, 'name': name})
body = {
    'name': os.environ['RST_NAME'],
    'scopes': [s.strip() for s in os.environ['RST_SCOPES'].split(',')],
    'repositories': repos
}
print(json.dumps(body))
"
}

# Paginate GET /users/{user}/tokens (default page size is 20).
# Always returns a valid JSON array or calls die.
_rst_list_json() {
    _pg=1 _acc='[]'
    while true; do
        if [ -n "$FORGEJO_PASS" ]; then
            _chunk=$(curl -sS -u "${FORGEJO_USER}:${FORGEJO_PASS}" \
                "${FORGEJO_API}/users/${FORGEJO_USER}/tokens?limit=50&page=${_pg}")
        elif [ -n "$FORGEJO_TOKEN" ]; then
            _chunk=$(curl -sS -H "Authorization: token ${FORGEJO_TOKEN}" \
                "${FORGEJO_API}/users/${FORGEJO_USER}/tokens?limit=50&page=${_pg}")
        else
            die "FORGEJO_PASS or FORGEJO_TOKEN required"
        fi
        case "$_chunk" in
            "["*) ;;
            "") die "empty response — network or SSL failure" ;;
            *)
                _msg=$(printf '%s' "$_chunk" | $PY -c \
                    "import json,sys; print(json.load(sys.stdin).get('message','?'))" 2>/dev/null \
                    || printf '%s' "$_chunk")
                die "API error: ${_msg}" ;;
        esac
        _n=$(printf '%s' "$_chunk" | $PY -c "import json,sys; print(len(json.load(sys.stdin)))")
        [ "$_n" -gt 0 ] || break
        _acc=$(ACC="$_acc" CHUNK="$_chunk" $PY -c "
import json,os
print(json.dumps(json.loads(os.environ['ACC'])+json.loads(os.environ['CHUNK'])))")
        [ "$_n" -ge 50 ] || break
        _pg=$((_pg+1))
    done
    printf '%s' "$_acc"
}

_rst_tokens() { _rst_list_json; }

_rst_create() {
    local body
    body=$(_make_token_body "$1" "$2" "${3:-write:repository}")
    curl -sS -X POST \
        -u "${FORGEJO_USER}:${FORGEJO_PASS}" \
        -H "Content-Type: application/json" \
        -d "$body" \
        "${FORGEJO_API}/users/${FORGEJO_USER}/tokens"
}

_rst_delete() {
    curl -sS -X DELETE \
        -u "${FORGEJO_USER}:${FORGEJO_PASS}" \
        -o /dev/null -w "%{http_code}" \
        "${FORGEJO_API}/users/${FORGEJO_USER}/tokens/$1"
}

_extract_sha1() { $PY -c "import json,sys; d=json.load(sys.stdin); print(d.get('sha1') or '')"; }
_extract_msg()  { $PY -c "import json,sys; d=json.load(sys.stdin); print(d.get('message','(no message)'))"; }

# Validate that all scopes are valid RST scopes. Returns non-zero on failure.
_validate_rst_scopes() {
    RST_SCOPES="$1" $PY -c "
import sys, os
valid = {'read:repository', 'write:repository', 'read:issue', 'write:issue'}
bad = [s.strip() for s in os.environ['RST_SCOPES'].split(',') if s.strip() not in valid]
if bad:
    print('invalid RST scope(s): ' + ', '.join(bad), file=sys.stderr)
    print('valid: read:repository  write:repository  read:issue  write:issue', file=sys.stderr)
    sys.exit(1)
"
}

# Build '--repo org/repo ...' args string from comma-separated repos_csv
_repo_args() {
    printf '%s' "$1" | $PY -c "
import sys
repos = [r.strip() for r in sys.stdin.read().split(',') if r.strip()]
print(' '.join('--repo ' + r for r in repos))
"
}

# Print new token value prominently; sha1 also echoed to stdout for pipe capture.
_print_secret() {
    local name="$1" sha1="$2"
    if [ -t 2 ]; then
        FORGEJO_USER="$FORGEJO_USER" RST_NAME="$name" RST_SHA1="$sha1" \
        $PY -c "
import sys, os
bot  = os.environ['FORGEJO_USER']
name = os.environ['RST_NAME']
sha1 = os.environ['RST_SHA1']

Y='\033[33m'; B='\033[1m'; D='\033[2m'; G='\033[32m'; C='\033[36m'; R='\033[0m'

rows  = [('user',  bot,  D),
         ('name',  name, B),
         ('value', sha1, Y+B)]
lw    = max(len(k) for k,v,_ in rows)
vw    = max(len(v) for k,v,_ in rows)
inner = lw + 3 + vw

title   = ' token saved '
avail   = inner + 4 - len(title)
ld      = '─' * (avail // 2)
rd      = '─' * (avail - avail // 2)

top = '  ╭' + ld + Y + B + title + R + rd + '╮'
bot = '  ╰' + '─' * (inner + 4) + '╯'

print(file=sys.stderr)
print(top, file=sys.stderr)
print('  │' + ' ' * (inner + 4) + '│', file=sys.stderr)
for k, v, vc in rows:
    kpad = ' ' * (lw - len(k))
    vpad = ' ' * (vw - len(v))
    print('  │  ' + D + k + kpad + R + '   ' + vc + v + vpad + R + '  │', file=sys.stderr)
print('  │' + ' ' * (inner + 4) + '│', file=sys.stderr)
print(bot, file=sys.stderr)
print(file=sys.stderr)
" >&2
    else
        printf 'SECRET user=%s name=%s value=%s\n' "$FORGEJO_USER" "$name" "$sha1" >&2
    fi
    printf '%s\n' "$sha1"  # stdout — TOKEN=$(sh rst-dev.sh create ...)
}

# ── commands ──────────────────────────────────────────────────────────────────

CMD="${1:-}"
[ -n "$CMD" ] && [ "$CMD" != "--help" ] && [ "$CMD" != "-h" ] && \
    log "${_B}${FORGEJO_USER}${_R}  ${_D}@${_R}  ${_C}${FORGEJO_URL}${_R}  ${_D}»${_R}  ${_B}${CMD}${_R}"
shift || true

case "$CMD" in

# ─────────────────────────────────────────────────────────── list ──
list)
    _JSON=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --json) _JSON=true; shift ;;
            *) die "list: unknown arg: $1" ;;
        esac
    done
    _TOKENS=$(_rst_tokens)
    if [ "$_JSON" = "true" ]; then
        printf '%s\n' "$_TOKENS"
    else
        _FORGEJO_DB="${FORGEJO_DB:-/var/db/forgejo/data/forgejo.db}"
        _DATES=$(sqlite3 "$_FORGEJO_DB" "SELECT id||'|'||created_unix||'|'||updated_unix FROM access_token WHERE resource_all_repos=0" 2>/dev/null || true)
        export _DATES
        printf '%s\n' "$_TOKENS" | $PY -c "
import json, sys, os, datetime

tokens = [t for t in json.load(sys.stdin) if t.get('repositories')]
tty    = sys.stderr.isatty()

G  = '\033[32m'  if tty else ''
Y  = '\033[33m'  if tty else ''
C  = '\033[36m'  if tty else ''
B  = '\033[1m'   if tty else ''
D  = '\033[2m'   if tty else ''
R  = '\033[0m'   if tty else ''

if not tokens:
    print(D + '  (no tokens found)' + R, file=sys.stderr)
    sys.exit(0)

dates = {}
for line in os.environ.get('_DATES', '').splitlines():
    if '|' in line:
        parts = line.split('|', 2)
        if len(parts) < 2: continue
        try:
            tid = int(parts[0])
            dates[tid] = (datetime.datetime.fromtimestamp(int(parts[1]), datetime.timezone.utc).strftime('%Y-%m-%d'),
                          datetime.datetime.fromtimestamp(int(parts[2]), datetime.timezone.utc).strftime('%Y-%m-%d') if len(parts) > 2 and parts[2] else '')
        except Exception:
            pass

rows = []
for t in tokens:
    repos  = ', '.join(r.get('full_name','') for r in (t.get('repositories') or []))
    scopes = ', '.join(t.get('scopes') or [])
    last8   = '*' + (t.get('token_last_eight') or '?')
    d = dates.get(t['id'], ('', ''))
    rows.append((str(t['id']), t['name'], last8, repos or '(unrestricted)', scopes, d[0], d[1]))

H = ('ID', 'NAME', 'LAST8', 'REPOS', 'SCOPES', 'CREATED', 'UPDATED')
W = [max(len(h), *(len(r[i]) for r in rows)) for i, h in enumerate(H)]
s = '  '
pad = lambda v, w: v + ' ' * (w - len(v))

hdr = s.join(D + B + pad(h, W[i]) + R for i, h in enumerate(H))
div = s.join(D + '─' * W[i] + R for i in range(len(H)))

print(file=sys.stderr)
print('  ' + hdr, file=sys.stderr)
print('  ' + div, file=sys.stderr)
for r in rows:
    sc = (G + B) if 'write' in r[4] else Y
    cols = [
        D  + pad(r[0], W[0]) + R,
        B  + pad(r[1], W[1]) + R,
        D  + pad(r[2], W[2]) + R,
        C  + pad(r[3], W[3]) + R,
        sc + pad(r[4], W[4]) + R,
        D  + pad(r[5], W[5]) + R,
        D  + r[6] + R,
    ]
    print('  ' + s.join(cols), file=sys.stderr)
print(file=sys.stderr)
" >&2
    fi
    ;;

# ────────────────────────────────────────────────────────── audit ──
audit)
    [ -n "$DATA_PATH" ] || die "DATA_PATH is required for audit"
    RST_CSV="${DATA_PATH}/projects.rst.csv"
    [ -f "$RST_CSV" ] || die "not found: ${RST_CSV}"

    log "csv  ${_C}${RST_CSV##*/}${_R}"

    _TOKENS=$(_rst_tokens)

    CSV_NAMES=$(tail -n +2 "$RST_CSV" | tr -d '\r' | cut -d, -f3 | grep -v '^[[:space:]]*$' || true)

    FORGEJO_DATA=$(printf '%s\n' "$_TOKENS" | $PY -c "
import json,sys
for t in json.load(sys.stdin):
    repos = ', '.join(r.get('full_name','') for r in (t.get('repositories') or []))
    print(t['name'], repos or '(unrestricted)', sep='\t')
")

    CSV_NAMES="$CSV_NAMES" FORGEJO_DATA="$FORGEJO_DATA" \
    $PY -c "
import sys, os

csv_raw    = os.environ.get('CSV_NAMES','').strip().splitlines()
fg_raw     = os.environ.get('FORGEJO_DATA','').strip().splitlines()

fg = {}
for line in fg_raw:
    if not line: continue
    parts = line.split('\t', 1)
    fg[parts[0]] = parts[1] if len(parts) > 1 else ''

csv_set = set(n.strip() for n in csv_raw if n.strip())
fg_set  = set(fg.keys())

missing = sorted(csv_set - fg_set)
orphan  = sorted(fg_set  - csv_set)
ok      = sorted(csv_set & fg_set)

tty = sys.stderr.isatty()
G  = '\033[32m'  if tty else ''
RD = '\033[31m'  if tty else ''
Y  = '\033[33m'  if tty else ''
B  = '\033[1m'   if tty else ''
D  = '\033[2m'   if tty else ''
R  = '\033[0m'   if tty else ''

def section(title, items, color):
    if not items: return
    print(file=sys.stderr)
    tline = '── ' + title + ' '
    pad = '─' * max(0, 56 - len(tline))
    print('  ' + D + tline + pad + R, file=sys.stderr)
    for name in items:
        repo = fg.get(name, '(csv only)')
        print('  ' + color + B + name + R + '  ' + D + repo + R, file=sys.stderr)

section('missing in forgejo  →  run sync', missing, RD)
section('orphan — not in csv  →  run sync --prune', orphan, Y)
section('ok', ok, G)

print(file=sys.stderr)
n_m, n_o = len(missing), len(orphan)
if n_m == 0 and n_o == 0:
    print('  ' + G + B + '✓' + R + '  all ' + str(len(ok)) + ' tokens in sync', file=sys.stderr)
    sys.exit(0)
else:
    parts = []
    if n_m: parts.append(str(n_m) + ' missing')
    if n_o: parts.append(str(n_o) + ' orphan')
    print('  ' + RD + B + '✗' + R + '  ' + ', '.join(parts) + ' — run sync / sync --prune to fix', file=sys.stderr)
    sys.exit(1)
" >&2
    ;;

# ─────────────────────────────────────────────────────────── sync ──
sync)
    PRUNE=false
    DRY=false
    while [ $# -gt 0 ]; do
        case "$1" in
            --prune)    PRUNE=true; shift ;;
            --dry-run)  DRY=true;   shift ;;
            *) die "sync: unknown arg: $1" ;;
        esac
    done
    [ -n "$DATA_PATH" ] || die "DATA_PATH is required for sync"
    [ "$DRY" = "true" ] || [ -n "$FORGEJO_PASS" ] || die "FORGEJO_PASS required for sync"
    RST_CSV="${DATA_PATH}/projects.rst.csv"
    [ -f "$RST_CSV" ] || die "not found: ${RST_CSV}"

    _dry_pfx=""
    [ "$DRY" = "false" ] || _dry_pfx="${_Y}[dry-run]${_R}  "

    log "${_dry_pfx}csv  ${_C}${RST_CSV##*/}${_R}"
    LIST_JSON=$(_rst_tokens)

    EXISTING_NAMES=$(printf '%s' "$LIST_JSON" | $PY -c "
import json,sys
for t in json.load(sys.stdin): print(t['name'])
")

    # Run the create loop in the current shell (heredoc, not pipe) so counters persist.
    _nc=0 _ns=0 _nf=0

    _GLOBAL_USER="$FORGEJO_USER"
    while IFS=, read -r repo_org repo_name token_name token_scopes token_user; do
        [ -n "$token_name" ] || continue
        FORGEJO_USER="${token_user:-$_GLOBAL_USER}"
        if printf '%s\n' "$EXISTING_NAMES" | grep -qx "$token_name"; then
            last8=$(printf '%s' "$LIST_JSON" | RST_N="$token_name" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n: print(t.get('token_last_eight') or '?'); break
")
            log "skip  ${token_name}  ${_D}(*${last8})${_R}"
            _ns=$((_ns+1))
        else
            log "${_dry_pfx}${_ARR}  ${token_name}  ${_D}${repo_org}/${repo_name}  [${token_scopes}]${_R}"
            if [ "$DRY" = "true" ]; then
                _nc=$((_nc+1))
            else
                if ! _validate_rst_scopes "$token_scopes"; then
                    log "invalid scope for ${token_name} — skip" "WARN"
                    _nf=$((_nf+1))
                    continue
                fi
                resp=$(_rst_create "$token_name" "${repo_org}/${repo_name}" "$token_scopes") || {
                    log "curl failed for ${token_name}" "WARN"
                    _nf=$((_nf+1))
                    continue
                }
                sha1=$(printf '%s' "$resp" | _extract_sha1)
                if [ -n "$sha1" ]; then
                    log "created  ${token_name}" "OK"
                    _print_secret "$token_name" "$sha1" > /dev/null
                    _nc=$((_nc+1))
                else
                    msg=$(printf '%s' "$resp" | _extract_msg)
                    log "failed  ${token_name}  ${_D}${msg}${_R}" "WARN"
                    _nf=$((_nf+1))
                fi
            fi
        fi
    done << EOCSV
$(tail -n +2 "$RST_CSV" | tr -d '\r')
EOCSV

    FORGEJO_USER="$_GLOBAL_USER"
    _np=0
    if [ "$PRUNE" = "true" ]; then
        log "${_dry_pfx}prune pass"
        WANTED=$(tail -n +2 "$RST_CSV" | tr -d '\r' | cut -d, -f3)

        while IFS=$(printf '\t') read -r tid tname; do
            if ! printf '%s\n' "$WANTED" | grep -qx "$tname"; then
                log "${_dry_pfx}prune  ${tname}  ${_D}(id=${tid})${_R}"
                if [ "$DRY" = "false" ]; then
                    http=$(_rst_delete "$tid")
                    if [ "$http" = "204" ]; then
                        log "pruned  ${tname}" "OK"
                        _np=$((_np+1))
                    else
                        log "prune HTTP ${http}: ${tname}" "WARN"
                    fi
                else
                    _np=$((_np+1))
                fi
            fi
        done << EOPJ
$(printf '%s' "$LIST_JSON" | $PY -c "
import json,sys
for t in json.load(sys.stdin): print(str(t['id']), t['name'], sep='\t')
")
EOPJ
    fi

    if [ "$PRUNE" = "true" ]; then
        log "${_dry_pfx}done  created: ${_nc}  skipped: ${_ns}  failed: ${_nf}  pruned: ${_np}" "OK"
    else
        log "${_dry_pfx}done  created: ${_nc}  skipped: ${_ns}  failed: ${_nf}" "OK"
    fi
    [ "$_nf" = "0" ] || exit 1
    ;;

# ────────────────────────────────────────────────────────── create ──
create)
    NAME="" REPOS="" SCOPES="write:repository" _ORG="" _REPO=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --name)   NAME="$2";    shift 2 ;;
            --scopes) SCOPES="$2";  shift 2 ;;
            --repo)
                case "$2" in
                    */*)  [ -n "$REPOS" ] && REPOS="${REPOS}," ; REPOS="${REPOS}${2}" ;;
                    *)    _REPO="$2" ;;
                esac
                shift 2 ;;
            --org)    _ORG="$2";    shift 2 ;;
            *) die "create: unknown arg: $1" ;;
        esac
    done
    # legacy --org ORG --repo REPO compat
    [ -n "$_ORG" ] && [ -n "$_REPO" ] && { [ -n "$REPOS" ] && REPOS="${REPOS}," ; REPOS="${REPOS}${_ORG}/${_REPO}"; }
    [ -n "$NAME" ]  || die "create: --name required"
    [ -n "$REPOS" ] || die "create: --repo ORG/REPO required"
    [ -n "$FORGEJO_PASS" ] || die "FORGEJO_PASS required"
    _validate_rst_scopes "$SCOPES" || die "invalid scopes — abort"

    log "${_ARR}  ${NAME}  ${_D}${REPOS}  [${SCOPES}]${_R}"
    resp=$(_rst_create "$NAME" "$REPOS" "$SCOPES")
    sha1=$(printf '%s' "$resp" | _extract_sha1)
    if [ -n "$sha1" ]; then
        log "created  ${NAME}" "OK"
        _print_secret "$NAME" "$sha1"
    else
        msg=$(printf '%s' "$resp" | _extract_msg)
        case "$msg" in
            *"same name"*|*"already exists"*)
                log "token '${NAME}' already exists" "FAIL"
                log "  to update: sh <wrapper> rotate --name ${NAME}" "WARN"
                exit 1 ;;
            *)
                die "create failed: ${msg}" ;;
        esac
    fi
    ;;

# ─────────────────────────────────────────────────────────── check ──
check)
    NAME="" TOKEN_VAL="" ORG="" REPO=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --name)  NAME="$2";      shift 2 ;;
            --token) TOKEN_VAL="$2"; shift 2 ;;
            --org)   ORG="$2";       shift 2 ;;
            --repo)  REPO="$2";      shift 2 ;;
            *) die "check: unknown arg: $1" ;;
        esac
    done

    if [ -n "$TOKEN_VAL" ]; then
        [ -n "$ORG" ]  || die "check: --org required with --token"
        [ -n "$REPO" ] || die "check: --repo required with --token"
        http=$(curl -sS -o /dev/null -w "%{http_code}" \
            -H "Authorization: token ${TOKEN_VAL}" \
            "${FORGEJO_API}/repos/${ORG}/${REPO}")
        if [ "$http" = "200" ]; then
            log "valid  ${_C}${ORG}/${REPO}${_R}" "OK"
        else
            log "invalid or expired  ${_D}(HTTP ${http})${_R}  ${ORG}/${REPO}" "FAIL"
            exit 1
        fi

    elif [ -n "$NAME" ]; then
        _TOKENS=$(_rst_tokens)
        row=$(printf '%s\n' "$_TOKENS" | RST_N="$NAME" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n:
        repos  = ', '.join(r.get('full_name','') for r in (t.get('repositories') or []))
        scopes = ', '.join(t.get('scopes') or [])
        print(str(t['id']), t.get('token_last_eight') or '?', repos or '(unrestricted)', scopes, sep='\t')
        break
")
        if [ -n "$row" ]; then
            log "exists  ${NAME}" "OK"
            printf '%s\n' "$row" | $PY -c "
import sys
parts = sys.stdin.read().strip().split('\t')
labels = ['id', 'last8', 'repos', 'scopes']
tty = sys.stderr.isatty()
D='\033[2m' if tty else ''; C='\033[36m' if tty else ''
G='\033[32m' if tty else ''; Y='\033[33m' if tty else ''
B='\033[1m'  if tty else ''; R='\033[0m'  if tty else ''
colors = [D, D, C, (G+B) if 'write' in parts[3] else Y]
print(file=sys.stderr)
for i, (l, v) in enumerate(zip(labels, parts)):
    print('  ' + D + l + R + '  ' + colors[i] + v + R, file=sys.stderr)
print(file=sys.stderr)
" >&2
        else
            log "not found  ${NAME}" "FAIL"
            exit 1
        fi

    else
        die "check: --name NAME  or  --token VALUE --org ORG --repo REPO"
    fi
    ;;

# ────────────────────────────────────────────────────────── rotate ──
rotate)
    NAME=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --name) NAME="$2"; shift 2 ;;
            *) die "rotate: unknown arg: $1" ;;
        esac
    done
    [ -n "$NAME" ] || die "rotate: --name required"
    [ -n "$FORGEJO_PASS" ] || die "FORGEJO_PASS required"

    log "rotate  ${NAME}"
    _TOKENS=$(_rst_tokens)
    old=$(printf '%s\n' "$_TOKENS" | RST_N="$NAME" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n:
        repos = t.get('repositories') or []
        repos_csv = ','.join(r['owner']+'/'+r['name'] for r in repos)
        scopes = ','.join(t.get('scopes') or ['write:repository'])
        print(str(t['id']), repos_csv, scopes, sep='\t')
        break
")
    [ -n "$old" ] || die "not found: ${NAME}"

    old_id=$(    printf '%s' "$old" | cut -f1)
    old_repos=$( printf '%s' "$old" | cut -f2)
    old_scopes=$(printf '%s' "$old" | cut -f3)
    _rargs=$(_repo_args "$old_repos")

    # Recovery hint before any destructive step.
    log "recovery if rotate fails: sh <wrapper> create --name ${NAME} ${_rargs} --scopes ${old_scopes}" "WARN"

    log "revoke  ${_D}id=${old_id}  ${old_repos}  [${old_scopes}]${_R}"
    http=$(_rst_delete "$old_id")
    [ "$http" = "204" ] || die "delete failed: HTTP ${http}"
    log "old token revoked" "OK"

    log "${_ARR}  new  ${_D}${old_repos}${_R}"
    resp=$(_rst_create "$NAME" "$old_repos" "$old_scopes") || {
        log "curl failed — old token is GONE, recreate with:" "ERROR"
        log "  sh <wrapper> create --name ${NAME} ${_rargs} --scopes ${old_scopes}" "WARN"
        exit 1
    }
    sha1=$(printf '%s' "$resp" | _extract_sha1)
    if [ -n "$sha1" ]; then
        log "rotated  ${NAME}" "OK"
        _print_secret "$NAME" "$sha1"
    else
        msg=$(printf '%s' "$resp" | _extract_msg)
        log "create FAILED: ${msg}" "ERROR"
        log "old token is GONE — recreate with:" "WARN"
        log "  sh <wrapper> create --name ${NAME} ${_rargs} --scopes ${old_scopes}" "WARN"
        exit 1
    fi
    ;;

# ─────────────────────────────────────────────────────── rotate-all ──
rotate-all)
    [ -n "$DATA_PATH" ] || die "DATA_PATH required for rotate-all"
    [ -n "$FORGEJO_PASS" ] || die "FORGEJO_PASS required"
    RST_CSV="${DATA_PATH}/projects.rst.csv"
    [ -f "$RST_CSV" ] || die "not found: ${RST_CSV}"

    log "csv  ${_C}${RST_CSV##*/}${_R}"
    _TOKENS=$(_rst_tokens)
    _nc=0 _nf=0

    _GLOBAL_USER="$FORGEJO_USER"
    while IFS=, read -r repo_org repo_name token_name token_scopes token_user; do
        [ -n "$token_name" ] || continue
        FORGEJO_USER="${token_user:-$_GLOBAL_USER}"

        old=$(printf '%s\n' "$_TOKENS" | RST_N="$token_name" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n:
        repos = t.get('repositories') or []
        repos_csv = ','.join(r['owner']+'/'+r['name'] for r in repos)
        scopes = ','.join(t.get('scopes') or ['write:repository'])
        print(str(t['id']), repos_csv, scopes, sep='\t')
        break
")
        if [ -z "$old" ]; then
            log "not found in Forgejo — skip: ${token_name}" "WARN"
            _nf=$((_nf+1))
            continue
        fi

        old_id=$(    printf '%s' "$old" | cut -f1)
        old_repos=$( printf '%s' "$old" | cut -f2)
        old_scopes=$(printf '%s' "$old" | cut -f3)
        _rargs=$(_repo_args "$old_repos")

        log "recovery: sh <wrapper> create --name ${token_name} ${_rargs} --scopes ${old_scopes}" "WARN"
        log "revoke  ${_D}${token_name}  id=${old_id}  ${old_repos}${_R}"
        http=$(_rst_delete "$old_id")
        if [ "$http" != "204" ]; then
            log "revoke FAILED HTTP ${http}: ${token_name}" "FAIL"
            _nf=$((_nf+1))
            continue
        fi

        resp=$(_rst_create "$token_name" "$old_repos" "$old_scopes") || {
            log "curl failed — old token GONE, recreate manually:" "ERROR"
            log "  sh <wrapper> create --name ${token_name} ${_rargs} --scopes ${old_scopes}" "WARN"
            _nf=$((_nf+1))
            continue
        }
        sha1=$(printf '%s' "$resp" | _extract_sha1)
        if [ -n "$sha1" ]; then
            log "rotated  ${token_name}" "OK"
            _print_secret "$token_name" "$sha1" > /dev/null
            _nc=$((_nc+1))
        else
            msg=$(printf '%s' "$resp" | _extract_msg)
            log "create FAILED: ${msg} — ${token_name}" "ERROR"
            log "  old token GONE — recreate: sh <wrapper> create --name ${token_name} ${_rargs} --scopes ${old_scopes}" "WARN"
            _nf=$((_nf+1))
        fi
    done << EOCSV
$(tail -n +2 "$RST_CSV" | tr -d '\r')
EOCSV

    FORGEJO_USER="$_GLOBAL_USER"
    log "done  rotated: ${_nc}  failed: ${_nf}" "OK"
    [ "$_nf" = "0" ] || exit 1
    ;;

# ────────────────────────────────────────────────────────── delete ──
delete)
    NAME=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --name) NAME="$2"; shift 2 ;;
            *) die "delete: unknown arg: $1" ;;
        esac
    done
    [ -n "$NAME" ] || die "delete: --name required"
    [ -n "$FORGEJO_PASS" ] || die "FORGEJO_PASS required"

    _TOKENS=$(_rst_tokens)
    tid=$(printf '%s\n' "$_TOKENS" | RST_N="$NAME" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n: print(t['id']); break
")
    [ -n "$tid" ] || die "not found: ${NAME}"

    log "delete  ${NAME}  ${_D}(id=${tid})${_R}"
    http=$(_rst_delete "$tid")
    [ "$http" = "204" ] \
        && log "deleted  ${NAME}" "OK" \
        || die "delete failed: HTTP ${http}"
    ;;

# ──────────────────────────────────────────────────────────── where ──
where)
    NAME=""
    while [ $# -gt 0 ]; do
        case "$1" in
            --name) NAME="$2"; shift 2 ;;
            *) die "where: unknown arg: $1" ;;
        esac
    done
    [ -n "$NAME" ] || die "where: --name required"

    if [ -n "$MMDAPP" ] && [ -d "${MMDAPP}/source" ]; then
        SEARCH_ROOT="${MMDAPP}/source"
    elif [ -n "$DATA_PATH" ]; then
        SEARCH_ROOT=$(cd "$DATA_PATH" && cd ../../../.. && pwd)
    else
        SEARCH_ROOT=$(pwd)
        log "MMDAPP not set — searching in current dir  ${_D}(set MMDAPP for full tree)${_R}" "WARN"
    fi

    log "where  ${_C}${NAME}${_R}"

    _TOKENS=$(_rst_tokens)
    info=$(printf '%s\n' "$_TOKENS" | RST_N="$NAME" $PY -c "
import json,sys,os
n=os.environ['RST_N']
for t in json.load(sys.stdin):
    if t['name']==n:
        repos  = ', '.join(r.get('full_name','') for r in (t.get('repositories') or []))
        scopes = ', '.join(t.get('scopes') or [])
        last8  = t.get('token_last_eight') or '?'
        print(str(t['id']), last8, repos or '(unrestricted)', scopes, sep='\t')
        break
")
    if [ -n "$info" ]; then
        tok_id=$(    printf '%s' "$info" | cut -f1)
        tok_last8=$( printf '%s' "$info" | cut -f2)
        tok_repos=$( printf '%s' "$info" | cut -f3)
        tok_scopes=$(printf '%s' "$info" | cut -f4)
        log "${_C}${tok_repos}${_R}  ${_D}id=${tok_id}  *${tok_last8}  [${tok_scopes}]${_R}" "OK"
    else
        log "not found in Forgejo: ${NAME}" "WARN"
        tok_last8=""
    fi

    log "search  ${_D}${SEARCH_ROOT}${_R}"

    # -F: fixed strings, not regex — token names like "rst-api.v2" must not be treated as patterns
    GREP_NAME=$(grep -rFn \
        --include="*.sh" --include="*.env" --include="*.yml" \
        --include="*.yaml" --include="*.json" --include="*.conf" \
        --include="*.ini" --include="*.csv" --include="*.feature" \
        "$NAME" "$SEARCH_ROOT" 2>/dev/null || true)

    GREP_LAST8=""
    if [ -n "$tok_last8" ] && [ "$tok_last8" != "?" ]; then
        GREP_LAST8=$(grep -rFn \
            --include="*.sh" --include="*.env" --include="*.yml" \
            --include="*.yaml" --include="*.json" --include="*.conf" \
            --include="*.ini" --include="*.csv" --include="*.feature" \
            "$tok_last8" "$SEARCH_ROOT" 2>/dev/null || true)
    fi

    SEARCH_ROOT="$SEARCH_ROOT" NAME="$NAME" LAST8="$tok_last8" \
    GREP_NAME="$GREP_NAME" GREP_LAST8="$GREP_LAST8" \
    $PY -c "
import sys, os, collections

root   = os.environ['SEARCH_ROOT']
name   = os.environ['NAME']
last8  = os.environ['LAST8']
gname  = os.environ['GREP_NAME']
glast8 = os.environ['GREP_LAST8']

tty = sys.stderr.isatty()
G='\033[32m' if tty else ''; Y='\033[33m' if tty else ''
C='\033[36m' if tty else ''; B='\033[1m'  if tty else ''
D='\033[2m'  if tty else ''; R='\033[0m'  if tty else ''

def parse_grep(raw):
    by_file = collections.OrderedDict()
    for line in raw.strip().splitlines():
        if not line: continue
        parts = line.split(':', 2)
        if len(parts) < 3: continue
        f, n, text = parts[0], parts[1], parts[2]
        rel = f[len(root)+1:] if f.startswith(root) else f
        by_file.setdefault(rel, []).append((n, text.strip()))
    return by_file

def print_section(title, by_file):
    print(file=sys.stderr)
    tline = '── ' + title + ' '
    pad   = '─' * max(0, 56 - len(tline))
    print('  ' + D + tline + pad + R, file=sys.stderr)
    for rel, hits in by_file.items():
        print('  ' + C + rel + R, file=sys.stderr)
        for lineno, text in hits:
            print('    ' + D + lineno + R + '  ' + text, file=sys.stderr)

by_name  = parse_grep(gname)
by_last8 = parse_grep(glast8)

found = False
if by_name:
    print_section('name: ' + name, by_name)
    found = True
if by_last8:
    deduped = {f: h for f, h in by_last8.items() if f not in by_name}
    if deduped:
        print_section('fingerprint: *' + last8, deduped)
        found = True

print(file=sys.stderr)
if found:
    print('  ' + D + 'hint' + R + '  after rotate — update value at the locations above', file=sys.stderr)
else:
    print('  ' + Y + '⚠' + R + '  no references found in ' + root, file=sys.stderr)
    print('  ' + D + 'hint' + R + '  search CI/CD secrets for a variable holding this token', file=sys.stderr)
print(file=sys.stderr)
" >&2
    ;;

# ─────────────────────────────────────────────────────────── help ──
""|--help|-h)
    cat >&2 << 'ENDHELP'
forgejo-rst.sh — Manage Forgejo Repository-Specific Tokens

Usage:
  forgejo-rst.sh [--user USERNAME] COMMAND [OPTIONS]

GLOBAL OPTION
  --user USERNAME
    Override FORGEJO_USER for this one call without changing the wrapper env.

    forgejo-rst --user admin list
    forgejo-rst --user deploy-bot create --repo org/myrepo --name rst-myrepo

CONFIG
  All runtime parameters come from /usr/local/etc/forgejo/conf/rst.env
  (deployed by setup.common-forgejo — not secret, no credentials):

    FORGEJO_URL    forgejo hostname
    FORGEJO_USER   default token owner (bot account)
    FORGEJO_API    API base URL (loopback on the forgejo host)
    DATA_PATH      path to forgejo-data dir (CSV files for sync/audit)

  Credentials are NEVER stored — the wrapper generates them ephemerally
  on each invocation via the forgejo CLI and discards them after.

  MMDAPP         set if you want `where` to search the full source tree

COMMANDS

  list [--json]
    Show all RSTs for FORGEJO_USER as a colored table.
    --json outputs raw JSON array to stdout (for scripting).

    forgejo-rst list
    forgejo-rst list --json | jq '.[].name'

  ─────────────────────────────────────────────────────────────────────────

  audit
    Compare projects.rst.csv against live Forgejo state.
    Shows missing tokens (in CSV, not in Forgejo) and orphans (in Forgejo,
    not in CSV). Exit code 1 if any discrepancies found — useful in CI.

    forgejo-rst audit

  ─────────────────────────────────────────────────────────────────────────

  sync [--dry-run] [--prune]
    Apply projects.rst.csv to Forgejo. Creates any token not yet present;
    skips existing ones (no update). With --prune also deletes orphan tokens.
    With --dry-run shows what would change without making any API writes.
    Validates scopes per row — invalid scope skips the row (counted as failed).
    Prints summary at end: created / skipped / failed / pruned.

    forgejo-rst sync
    forgejo-rst sync --prune
    forgejo-rst sync --dry-run
    forgejo-rst sync --dry-run --prune

    CSV format (DATA_PATH/projects.rst.csv):
      repo_org,repo_name,token_name,token_scopes,token_user
      dev,export-deliveries-mixed,rst-export-deliveries-mixed,write:repository,mdci-bot
      dev,export-profiles-mixed,rst-export-profiles-mixed,read:repository,mdci-bot
      token_user is optional — defaults to FORGEJO_USER from rst.env if blank

  ─────────────────────────────────────────────────────────────────────────

  create --repo ORG/REPO [--repo ORG2/REPO2 ...] --name NAME [--scopes SCOPES]
    Create one RST. Default scopes: write:repository.
    Multiple --repo args create a single token restricted to all listed repos.
    Token value is shown in a box and echoed to stdout for pipe capture.
    If a token with this name already exists, suggests rotate instead.
    Scopes are validated before the API call.

    forgejo-rst create --repo org/myrepo --name rst-myrepo

    # multi-repo (one token for two repos):
    forgejo-rst create --repo org/repo-a \
                       --repo org/repo-b \
                       --name rst-combined

    # capture token value into a variable:
    TOKEN=$(forgejo-rst create --repo org/myrepo --name rst-myrepo)

    Available scopes: read:repository  write:repository  read:issue  write:issue
    Multiple scopes:  --scopes "read:repository,write:issue"

    Legacy form still works: --org ORG --repo REPO (single repo only)

  ─────────────────────────────────────────────────────────────────────────

  check --name NAME
    Verify a token exists by name in the Forgejo token list.
    Shows id, last8, repos, and scopes.

    forgejo-rst check --name rst-myrepo

  check --token VALUE --org ORG --repo REPO
    Live test: call the API with the token value and verify HTTP 200.
    Use this after rotate to confirm the new token actually works.

    forgejo-rst check --token <sha1> --org org --repo myrepo

  ─────────────────────────────────────────────────────────────────────────

  rotate --name NAME
    Revoke old RST and immediately create a new one with the same name,
    repos, and scopes. Works for multi-repo tokens — all repos are preserved.
    Prints a recovery command before revoking.

    forgejo-rst rotate --name rst-myrepo

    After rotate: run where to find what to update, then
    run check --token <new-value> to confirm it works.

  ─────────────────────────────────────────────────────────────────────────

  rotate-all
    Rotate every token listed in projects.rst.csv.
    Reads current repo/scopes from Forgejo (not CSV) — preserves actual state.
    Prints recovery command before each revoke. Continues on failure.
    Use after a security incident or as a scheduled credential rotation.

    forgejo-rst rotate-all

  ─────────────────────────────────────────────────────────────────────────

  delete --name NAME
    Delete a token by name. Irreversible.

    forgejo-rst delete --name rst-test

  ─────────────────────────────────────────────────────────────────────────

  where --name NAME
    Show which files in the source tree reference this token (by name and
    by last8 fingerprint). Useful after rotate to find what needs updating.

    forgejo-rst where --name rst-myrepo

    Search root: $MMDAPP/source if set, otherwise walks up from DATA_PATH.
    File types searched: .sh .env .yml .yaml .json .conf .ini .csv .feature

TYPICAL WORKFLOWS

  # Add new RST for a repo:
  forgejo-rst create --repo org/myrepo --name rst-myrepo
  # → copy token value from the box into CI/CD secret

  # Add RST covering two repos at once:
  forgejo-rst create --repo org/repo-a --repo org/repo-b --name rst-combined

  # Check everything is in sync:
  forgejo-rst audit

  # Preview what sync would do before running it:
  forgejo-rst sync --dry-run --prune

  # Rotate an existing RST (e.g. after credential leak):
  forgejo-rst where  --name rst-myrepo   # see what uses it
  forgejo-rst rotate --name rst-myrepo   # get new value
  forgejo-rst check  --token <new-value> --org org --repo myrepo

  # Rotate all tokens from CSV at once:
  forgejo-rst rotate-all

  # Machine-readable token list for scripting:
  forgejo-rst list --json | jq -r '.[].name'

  # Bulk provision from CSV:
  forgejo-rst sync
  # or to also clean up orphans:
  forgejo-rst sync --prune
ENDHELP
    exit 1
    ;;

*)
    die "unknown command: ${CMD} — run without args for help"
    ;;

esac
