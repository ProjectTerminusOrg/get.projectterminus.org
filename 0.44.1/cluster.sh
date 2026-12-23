#!/bin/sh
# Terminus: add your own account on a cluster as a node (v0.42.6). Version 0.44.1.
#
# The app's line downloads this script by its versioned URL into a fresh directory of your own (mktemp -d under
# /tmp), checks its SHA-256 and runs it from there on the cluster's login node, as yourself:
#   TERMINUS_JOIN=<code> sh "$d/cluster.sh" --instance <https://your.instance> [--dir <dir>] [--apptainer <path>]
# `terminus-node update` runs it as `sh cluster.sh --update --dir <dir>`: the saved instance, credential and settings are
# kept.
#
# What it does, all as you and inside one directory of your own (`--dir`, by default ~/terminus-node): checks this
# machine (x86-64, its C library, the network, the site's Apptainer and user namespaces); installs uv, Python, the
# node's requirements (--require-hashes) and its wheel, every download checked by the SHA-256 pinned below before it is
# used, into <dir>/<version> with a `current` link; then runs `terminus-node setup --cluster`, which asks its questions
# on your terminal, joins, fetches the first image, checks the scheduler and starts the node as your user service where
# lingering is on. It never asks for an administrator's rights, refuses to run as root, creates no user and writes no
# system unit. Run again, it resumes: what is done is kept.
#
# The join code is used once, never printed or written to a file, and never in a process's arguments: setup reads it on
# its standard input.
#
# This file is rendered by scripts/render_install.py from deploy/get/cluster.sh.in; edit the template, not a copy.
#
# The whole script is one group, closed by `exit` (security-3 N3): sh reads a script while it runs, and bash, unlike dash,
# reads the file again after each command, so a check of this file's own (below) could be rewritten before it runs.
# A group is read and parsed whole before any of it runs, in every shell, and nothing after it is ever read.
{
set -eu
set +x
# A shell that takes its options from the caller's environment (bash run as sh reads an exported SHELLOPTS) could hold
# allexport: off, so no assignment below is exported.
set +a
# The app's line gives the join code in the environment (TERMINUS_JOIN): kept in a variable of this shell's own (never
# exported) and unset at once, so no command this script runs inherits it.
unset JOIN
JOIN=${TERMINUS_JOIN:-}
unset TERMINUS_JOIN
umask 077
# No variable of the caller's may change what uv, pip or Python trust or load (UV_PYTHON_DOWNLOADS_JSON_URL would
# replace the table of Python's digests, PYTHONPATH what the node imports): each is unset for this script and its
# children.
for tool_variable in $(env | sed -n -e 's/^\(UV_[A-Za-z0-9_]*\)=.*/\1/p' -e 's/^\(PIP_[A-Za-z0-9_]*\)=.*/\1/p' \
    -e 's/^\(PYTHON[A-Za-z0-9_]*\)=.*/\1/p'); do
    printf 'Note: %s is set in this environment and is ignored.\n' "$tool_variable"
    unset "$tool_variable"
done

say() { printf '%s\n' "$*"; }
step() { printf '\n== %s\n' "$*"; }
fail() {
    printf 'terminus-cluster: %s\n' "$*" >&2
    exit 1
}
usage_fail() {
    printf 'terminus-cluster: %s\n' "$*" >&2
    printf '%s\n' "$USAGE" >&2
    exit "$EXIT_USAGE"
}

# --- no root ----------------------------------------------------------------------------------------------------------
# A cluster account's node is the member's own: it runs as the member, never as root, and nothing here raises its rights.
uid=$(id -u) || fail "could not read your user id (id -u)"
case "$uid" in
'' | *[!0-9]*) fail "could not read your user id (id -u answered '$uid')" ;;
esac
[ "$uid" -ne 0 ] \
    || fail "run this as your own user, not as root: a cluster account's node needs no administrator's rights"

# --- this script's own file (security-1 M1, defence in depth) ---------------------------------------------------------
# Whoever may write this file could change it, as you and with the code: the script is one group, read whole before it
# runs (security-3 N3), so a change made after this check is never run. Run by hand from a shared directory, it stops
# here when the file is not yours, others may write it, or the group may write it and reach it.
case "$0" in
*/*) self_file=$0 ;;
*) self_file=./$0 ;;
esac
if [ -f "$self_file" ]; then
    self_shared=$(find "$self_file" -maxdepth 0 \( ! -user "$uid" -o -perm -002 \) -print 2>/dev/null) \
        || self_shared=$self_file
    if [ -z "$self_shared" ] && [ -n "$(find "$self_file" -maxdepth 0 -perm -020 -print 2>/dev/null)" ]; then
        self_shared=$(find "$(dirname -- "$self_file")" -maxdepth 0 \( ! -user "$uid" -o -perm /011 \) -print \
            2>/dev/null) || self_shared=$self_file
    fi
    [ -z "$self_shared" ] \
        || fail "$self_file is not yours alone (owner $(stat -c %U -- "$self_file" 2>/dev/null || printf '?'), mode $(stat -c %a -- "$self_file" 2>/dev/null || printf '?')): whoever may write it could change what this script runs, as you. Download it into a directory of your own (d=\$(mktemp -d /tmp/terminus-cluster.XXXXXX)) and run it from there, as the app's line does."
fi

# --- pinned by the release (rendered) ---------------------------------------------------------------------------------
VERSION='0.44.1'
WHEEL_NAME='terminus_node-0.44.1-py3-none-any.whl'
WHEEL_SHA256='593496af29236966150b420f676315d94a1cc87447511062b2083f5302c86978'
REQUIREMENTS_NAME='terminus_node-0.44.1-requirements.txt'
REQUIREMENTS_SHA256='f256c8b33c319ab6116dadc487dcf307f58f43320b3981d72c14baf3e23b4453'
IMAGE_PREFLIGHT='96d7d71313486dc303c8c42518f8fe5c5af4bcb69e3b36ed40d081e08529022f'
IMAGE_COMPUTE='f5dc23de51880c4090f896c305348d1dae373cd44f16eb200c6650904e645800'
IMAGE_AGENT='1729ade7af36f9cc6949ef87362d86e7c242b274b7cda8e8e78ce81b1b321e22'
REGISTRY_HOST='ghcr.io'
REPOSITORY='projectterminusorg/terminus-node'
REGISTRY_PREFIX='projectterminusorg'
UV_VERSION='0.12.5'
UV_URL='https://github.com/astral-sh/uv/releases/download/0.12.5/uv-x86_64-unknown-linux-gnu.tar.gz'
UV_SHA256='68a509da24b06b4223a1c0175fb5eb5bc79342b76cbeff0cfe51ac3f5b17b6b2'
PYTHON_VERSION='3.12.14'
# --- end of the pins --------------------------------------------------------------------------------------------------

DEFAULT_INDEX='https://pypi.org/simple/'
DEFAULT_APPTAINER=/usr/bin/apptainer
UNIT=terminus-node.service
# The mark of a node's directory, left by this script: a run again or an update finds its own directory by it.
MARK=.terminus-node
# Free space where the directory is: 20 GiB while any of this version's three runtime images is not held yet (they live
# there), 4 GiB once every one is. A cluster's quota may be smaller than the free space df sees: it must hold as much.
MIN_DISK_KIB=20971520
MIN_HELD_DISK_KIB=4194304
# The oldest C library uv's Python (python-build-standalone) and the pinned wheels (manylinux2014) run on: glibc 2.17.
GLIBC_MAJOR=2
GLIBC_MINOR=17
CONNECT_SECONDS=30
DOWNLOAD_SECONDS=1800
EXIT_USAGE=2
EXIT_CODE_REFUSED=3
USAGE='Usage: TERMINUS_JOIN=<code> sh terminus-cluster.sh --instance <https://instance> [--dir <dir>] [--apptainer <path>] [--yes]
       sh cluster.sh --update --dir <dir> [--yes]'

# --- arguments --------------------------------------------------------------------------------------------------------
# The join code comes only from TERMINUS_JOIN or the prompt: never as an argument, which other users of a login node can
# read in its process list.
INSTANCE=''
DIR=''
APPTAINER=''
ASSUME_YES=0
UPDATE=0
while [ "$#" -gt 0 ]; do
    case "$1" in
    --instance)
        [ "$#" -ge 2 ] || usage_fail "--instance needs the instance's address"
        INSTANCE=$2
        shift 2
        ;;
    --instance=*)
        INSTANCE=${1#--instance=}
        shift
        ;;
    --dir)
        [ "$#" -ge 2 ] || usage_fail "--dir needs a directory"
        DIR=$2
        shift 2
        ;;
    --dir=*)
        DIR=${1#--dir=}
        shift
        ;;
    --apptainer)
        [ "$#" -ge 2 ] || usage_fail "--apptainer needs the path of the site's apptainer"
        APPTAINER=$2
        shift 2
        ;;
    --apptainer=*)
        APPTAINER=${1#--apptainer=}
        shift
        ;;
    --yes | -y)
        ASSUME_YES=1
        shift
        ;;
    --update)
        UPDATE=1
        shift
        ;;
    -h | --help)
        say "$USAGE"
        say "  --dir        your own directory on the filesystem the compute nodes share (default: ~/terminus-node)"
        say "  --apptainer  the site's apptainer, when it is not /usr/bin/apptainer (owned by root, as its directories)"
        say "  --yes        answer setup's questions from its defaults (a run without a terminal)"
        say "  --update     install this version in the same directory, keeping the node's instance, credential and settings"
        exit 0
        ;;
    *)
        # An unknown argument is never printed: it may be a misplaced code.
        case "$1" in
        --join | --join=*) usage_fail "the join code is never an argument: the app's line gives it as TERMINUS_JOIN=<code>" ;;
        --[a-z]*) usage_fail "unknown option ${1%%=*}" ;;
        *) usage_fail "unexpected argument (not shown)" ;;
        esac
        ;;
    esac
done

check_instance() {
    case "$INSTANCE" in
    https://*) ;;
    *) usage_fail "--instance must be the instance's https:// address" ;;
    esac
    case "$INSTANCE" in
    *[!A-Za-z0-9.:/_-]*) usage_fail "--instance holds a character an instance's address does not" ;;
    esac
    while :; do
        case "$INSTANCE" in
        */) INSTANCE=${INSTANCE%/} ;;
        *) break ;;
        esac
    done
}
if [ "$UPDATE" = 1 ]; then
    [ -z "$JOIN" ] || usage_fail "--update takes no join code: the node keeps its credential"
    [ -z "$INSTANCE" ] || usage_fail "--update takes no --instance: it reads the node's saved instance"
    [ -n "$DIR" ] || usage_fail "--update needs --dir, the directory the node was installed in"
else
    [ -n "$INSTANCE" ] || usage_fail "--instance is required (the app's line names it)"
    check_instance
fi
if [ -n "$JOIN" ]; then
    case "$JOIN" in
    *[!A-Za-z0-9._~-]*) usage_fail "the join code is malformed (it is not shown); copy the app's line again" ;;
    esac
    [ "${#JOIN}" -le 256 ] || usage_fail "the join code is malformed (it is not shown); copy the app's line again"
fi

# --- helpers ----------------------------------------------------------------------------------------------------------
WORK=''
cleanup() {
    stty echo 2>/dev/null || true
    if [ -n "$WORK" ]; then rm -rf "$WORK"; fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

pem_certificates_only() {
    # pem_certificates_only <file>: one or more PEM certificates, and no other PEM block (no private key).
    LC_ALL=C awk '
        /^-----BEGIN CERTIFICATE-----$/ { if (inside) bad = 1; inside = 1; count++; next }
        /^-----END CERTIFICATE-----$/ { if (!inside) bad = 1; inside = 0; next }
        inside { if ($0 !~ /^[A-Za-z0-9+\/=]*$/) bad = 1; next }
        /^-----/ { bad = 1 }
        END { exit (bad || inside || count == 0) }
    ' "$1"
}
sha256_of() { sha256sum "$1" | cut -d ' ' -f 1; }
check_digest() {
    # check_digest <file> <pinned sha256> <what>: stop on a mismatch (the file is removed; nothing falls back).
    actual=$(sha256_of "$1")
    if [ "$actual" != "$2" ]; then
        rm -f "$1"
        fail "$3 does not match its pinned SHA-256 (pinned $2, got $actual). Nothing more is installed; nothing falls back to an unchecked download."
    fi
}
fetch_pinned() {
    # fetch_pinned <url> <file> <sha256> <what>: a release file (GitHub's), checked by its pinned SHA-256.
    curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 --max-redirs 5 --retry 3 \
        --connect-timeout "$CONNECT_SECONDS" --max-time "$DOWNLOAD_SECONDS" -o "$2" "$1" \
        || fail "could not download $4 from $1"
    check_digest "$2" "$3" "$4"
}
curl_overridable() {
    # curl for the instance, the registry and an overridden index: the live session's CA when one is set.
    if [ -n "$CA_BUNDLE" ]; then
        curl --cacert "$CA_BUNDLE" "$@"
    else
        curl "$@"
    fi
}
REGISTRY_HEADER=''
registry_token() {
    # The registry's anonymous bearer token for pulling the node's repository, always from its fixed /token.
    token_json="$WORK/token.json"
    curl_overridable -fsS --proto '=https' --tlsv1.2 --max-time 60 -o "$token_json" \
        "https://$REGISTRY/token?scope=repository:$REPOSITORY:pull&service=$REGISTRY" \
        || fail "the registry $REGISTRY gave no token for $REPOSITORY"
    token=$(sed -n 's/.*"token"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$token_json" | head -n 1)
    rm -f "$token_json"
    [ -n "$token" ] || fail "the registry $REGISTRY's token answer holds no token"
    # The header goes in a file (curl -H @file), so the token is never in an argument.
    REGISTRY_HEADER="$WORK/authorization"
    printf 'Authorization: Bearer %s\n' "$token" >"$REGISTRY_HEADER"
    token=''
}
fetch_blob() {
    # fetch_blob <sha256> <file> <what>: a blob of the node's ORAS artifact (its digest is its file's SHA-256),
    # first without a token, then with the registry's anonymous one after a Bearer challenge.
    blob_url="https://$REGISTRY/v2/$REPOSITORY/blobs/sha256:$1"
    if [ -z "$REGISTRY_HEADER" ]; then
        code=$(curl_overridable -sSL --proto '=https' --proto-redir '=https' --tlsv1.2 --max-redirs 5 --retry 3 \
            --connect-timeout "$CONNECT_SECONDS" --max-time "$DOWNLOAD_SECONDS" \
            -D "$WORK/headers" -o "$2" -w '%{http_code}' "$blob_url") \
            || fail "could not download $3 from $REGISTRY"
        case "$code" in
        200)
            rm -f "$WORK/headers"
            check_digest "$2" "$1" "$3"
            return 0
            ;;
        401)
            LC_ALL=C grep -qi '^www-authenticate:[[:space:]]*bearer' "$WORK/headers" \
                || fail "the registry $REGISTRY refused $3 without a bearer challenge (HTTP 401)"
            rm -f "$2" "$WORK/headers"
            registry_token
            ;;
        *)
            rm -f "$2" "$WORK/headers"
            fail "the registry $REGISTRY answered HTTP $code for $3"
            ;;
        esac
    fi
    curl_overridable -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 --max-redirs 5 --retry 3 \
        --connect-timeout "$CONNECT_SECONDS" --max-time "$DOWNLOAD_SECONDS" \
        -H "@$REGISTRY_HEADER" -o "$2" "$blob_url" \
        || fail "could not download $3 from $REGISTRY"
    check_digest "$2" "$1" "$3"
}
reachable() {
    # reachable <url> <name> [overridable]: any HTTP answer counts (a HEAD request, no body read).
    if [ "${3:-}" = overridable ]; then
        curl_overridable -sS --proto '=https' --head --max-time 20 -o /dev/null "$1" 2>/dev/null \
            || fail "this machine cannot reach $2 ($1); check its network and proxy"
    else
        curl -sS --proto '=https' --head --max-time 20 -o /dev/null "$1" 2>/dev/null \
            || fail "this machine cannot reach $2 ($1); check its network and proxy"
    fi
}
url_origin() { printf '%s\n' "$1" | sed -n 's#^\(https://[^/]*\).*#\1/#p'; }
not_root_held() {
    # not_root_held <path>: the first of <path> and the directories above it that root does not own or that anyone but
    # root may write (a link's own mode means nothing; its owner still counts), or empty when root alone holds them.
    held_path=$1
    while :; do
        if [ ! -e "$held_path" ] && [ ! -L "$held_path" ]; then
            printf '%s\n' "$held_path"
            return 0
        fi
        found=$(find "$held_path" -maxdepth 0 \( ! -user 0 -o ! -type l -perm /022 \) -print 2>/dev/null) \
            || found=$held_path
        if [ -n "$found" ]; then
            printf '%s\n' "$held_path"
            return 0
        fi
        [ "$held_path" != / ] || return 0
        held_path=$(dirname -- "$held_path")
    done
}
refuse_shared_from() {
    # refuse_shared_from <resolved directory> <the node's directory>: stop at the first of <directory> and the
    # directories above it, up to /, that neither root nor this user owns, or that group or others may write without
    # its sticky bit (OpenSSH's StrictModes rule: whoever may write it could rename what lies below and put their own
    # in its place).
    above=$1
    while :; do
        found=$(find "$above" -maxdepth 0 \( \( ! -user 0 ! -user "$uid" \) -o \( -perm /022 ! -perm -1000 \) \) \
            -print 2>/dev/null) || found=$above
        if [ -n "$found" ]; then
            fail "$above, above $2, is not yours or root's, or others may write it (owner $(stat -c %U -- "$above" 2>/dev/null || printf '?'), mode $(stat -c %a -- "$above" 2>/dev/null || printf '?')): whoever may write it could put their own directory in place of the node's. Name a directory under your home with --dir."
        fi
        [ "$above" != / ] || return 0
        above=$(dirname -- "$above")
    done
}
apptainer_release() {
    # apptainer_release <the first line of `apptainer --version`>: the version, when the line is Apptainer's own
    # `apptainer version <x.y...>`; else nothing (SingularityCE says `singularity-ce version ...`).
    case "$1" in
    'apptainer version '[0-9]*.[0-9]*) ;;
    *) return 0 ;;
    esac
    release=${1#apptainer version }
    case "$release" in
    *[!A-Za-z0-9.+~_-]*) return 0 ;;
    esac
    printf '%s\n' "$release"
}
apptainer_new_enough() {
    # apptainer_new_enough <version>: 1.3 or newer (install.sh's floor).
    printf '%s\n' "$1" | awk -F. '{ exit !($1 + 0 > 1 || ($1 + 0 == 1 && $2 + 0 >= 3)) }'
}
read_number() {
    # read_number <file>: the file's first line when it is a plain number, else nothing.
    number=$(head -n 1 "$1" 2>/dev/null || true)
    case "$number" in '' | *[!0-9]*) number='' ;; esac
    printf '%s' "$number"
}

# --- 1. this machine --------------------------------------------------------------------------------------------------
step "1. Checking this machine"
if [ "$UPDATE" = 1 ]; then
    say "This updates your cluster account's Terminus node to $VERSION, keeping its instance, credential and settings."
else
    say "This installs Terminus's node $VERSION for $INSTANCE in a directory of your own, as you. Every download is"
    say "checked by a pinned SHA-256."
fi
[ "$(uname -s)" = Linux ] || fail "the node runs on Linux only"
[ "$(uname -m)" = x86_64 ] || fail "the runtime images are for x86-64 only; this machine is $(uname -m)"
glibc=$(getconf GNU_LIBC_VERSION 2>/dev/null || true)
case "$glibc" in
'glibc '[0-9]*.[0-9]*) glibc=${glibc#glibc } ;;
*) fail "this machine's C library is not glibc (getconf GNU_LIBC_VERSION answered '${glibc:-nothing}'); uv's Python and the node's packages need glibc $GLIBC_MAJOR.$GLIBC_MINOR or newer" ;;
esac
printf '%s\n' "$glibc" | awk -F. -v major="$GLIBC_MAJOR" -v minor="$GLIBC_MINOR" \
    '{ exit !($1 + 0 > major || ($1 + 0 == major && $2 + 0 >= minor)) }' \
    || fail "this machine's C library is glibc $glibc; uv's Python and the node's packages need $GLIBC_MAJOR.$GLIBC_MINOR or newer"
say "Linux x86-64, glibc $glibc."

# --- 2. your directory ------------------------------------------------------------------------------------------------
step "2. Your directory"
if [ -z "$DIR" ]; then
    [ -n "${HOME:-}" ] || fail "HOME is not set: name the directory with --dir <dir>"
    DIR="$HOME/terminus-node"
fi
case "$DIR" in
/*) ;;
*) usage_fail "--dir must be an absolute path" ;;
esac
case "$DIR" in
*[!A-Za-z0-9._/+@-]*) usage_fail "--dir holds a character this script does not take in a path (letters, digits and . _ / + @ - only)" ;;
esac
while :; do
    case "$DIR" in
    ?*/) DIR=${DIR%/} ;;
    *) break ;;
    esac
done
case "$DIR" in
/ | */./* | */../* | */. | */.. | *//*) usage_fail "--dir must be a plain absolute path (no . or .. part)" ;;
esac
# The directory is the member's own: never a link at the top (one could point anywhere). Every check is made on its
# resolved path (a link above it is followed first): the directory is this user's and writable by no one else, and each
# directory above it, up to /, is root's or this user's and writable by no one else unless sticky (OpenSSH's StrictModes
# rule): whoever may write one of them could rename the node's directory and put their own in its place. One that does
# not exist yet is made, closed, in a parent that passes the same checks; one that exists must be empty or a node's.
if [ -L "$DIR" ]; then
    fail "$DIR is a symbolic link: name the directory itself with --dir"
fi
if [ "$UPDATE" = 1 ] && [ ! -d "$DIR" ]; then
    fail "there is no node in $DIR to update (it is not a directory): run the app's line instead"
fi
MADE=0
if [ ! -e "$DIR" ]; then
    parent=$(dirname -- "$DIR")
    [ -d "$parent" ] || fail "$parent does not exist: make it first, or name another directory with --dir"
    parent=$(cd -P -- "$parent" && pwd -P) || fail "could not enter $parent"
    case "$parent" in
    *[!A-Za-z0-9._/+@-]*) fail "$parent (resolved) has a character this script does not take (letters, digits and . _ / + @ - only): name another directory with --dir" ;;
    esac
    refuse_shared_from "$parent" "$DIR"
    mkdir -m 0700 -- "$parent/${DIR##*/}" || fail "could not make $DIR"
    # From the parent just checked, never the path as typed again (a link on it could have moved since).
    case "$parent" in
    /) DIR="/${DIR##*/}" ;;
    *) DIR="$parent/${DIR##*/}" ;;
    esac
    MADE=1
fi
[ -d "$DIR" ] || fail "$DIR is not a directory"
# From here on, every check and every path is the directory's resolved path.
named=$DIR
DIR=$(cd -P -- "$DIR" && pwd -P) || fail "could not enter $named"
case "$DIR" in
/?*) ;;
*) fail "$named resolves to $DIR, not a directory of your own: name another with --dir" ;;
esac
case "$DIR" in
*[!A-Za-z0-9._/+@-]*) fail "$named resolves to a path with a character this script does not take (letters, digits and . _ / + @ - only): name another with --dir" ;;
esac
[ "$DIR" = "$named" ] || say "$named is $DIR (resolved): its checks are made there."
[ -O "$DIR" ] || fail "$DIR is not yours: name a directory of your own with --dir"
if [ -n "$(find "$DIR" -maxdepth 0 -perm /022 -print)" ]; then
    fail "others may write $DIR (its mode is $(stat -c %a -- "$DIR")): close it (chmod go-w $DIR) or name another"
fi
refuse_shared_from "$(dirname -- "$DIR")" "$DIR"
# An existing directory is the node's only when it is empty or already holds a node (its settings, its state, or the
# mark this script leaves): never a home or a directory of other files, where `current`, `uv` or `python` would land
# among the member's own.
if [ "$MADE" = 1 ]; then
    say "Made $DIR (yours alone)."
elif [ ! -f "$DIR/node.env" ] && [ ! -d "$DIR/state" ] && [ ! -f "$DIR/$MARK" ] \
    && [ -n "$(find "$DIR" -mindepth 1 -maxdepth 1 -print -quit)" ]; then
    fail "$DIR holds other files and no node: name an empty directory, or one that does not exist yet, with --dir (the default is ~/terminus-node)"
fi
[ -f "$DIR/$MARK" ] || printf 'The directory of a Terminus node (cluster.sh). Remove it only with the node.\n' >"$DIR/$MARK"
say "The node, its settings, its state, its images and its work go in $DIR. It must be a directory of your own on the"
say "filesystem the compute nodes share (under your home, not /tmp or a login node's own disk), with no directory above"
say "it that others may write, and its quota must hold the runtime images: about 20 GiB."
WORK=$(mktemp -d "$DIR/.work.XXXXXX") || fail "could not make a working directory in $DIR"
VENV="$DIR/$VERSION"
NODE_BIN="$DIR/current/bin/terminus-node"
UV_DIR="$DIR/uv/$UV_VERSION"
SETTINGS="$DIR/node.env"
STATE="$DIR/state"

# --- the live session's overrides (the digests never change with them) ------------------------------------------------
REGISTRY=$REGISTRY_HOST
INDEX=$DEFAULT_INDEX
CA_BUNDLE=''
if [ -n "${TERMINUS_INSTALL_REGISTRY:-}" ]; then
    case "$TERMINUS_INSTALL_REGISTRY" in
    *[!A-Za-z0-9.:-]* | '' | :* | *: ) fail "TERMINUS_INSTALL_REGISTRY is a registry host (host or host:port)" ;;
    esac
    REGISTRY=$TERMINUS_INSTALL_REGISTRY
    say "Note: TERMINUS_INSTALL_REGISTRY is set: the node's files and images come from $REGISTRY (the digests are unchanged)."
fi
if [ -n "${TERMINUS_INSTALL_INDEX:-}" ]; then
    case "$TERMINUS_INSTALL_INDEX" in
    https://*) ;;
    *) fail "TERMINUS_INSTALL_INDEX must be an https:// address" ;;
    esac
    case "$TERMINUS_INSTALL_INDEX" in
    *[!A-Za-z0-9.:/_~%+-]*) fail "TERMINUS_INSTALL_INDEX holds a character an index address does not" ;;
    esac
    INDEX=$TERMINUS_INSTALL_INDEX
    say "Note: TERMINUS_INSTALL_INDEX is set: the requirements come from $INDEX (their hashes are unchanged)."
fi
if [ -n "${TERMINUS_INSTALL_CA_BUNDLE:-}" ]; then
    case "$TERMINUS_INSTALL_CA_BUNDLE" in
    /*) ;;
    *) fail "TERMINUS_INSTALL_CA_BUNDLE must be an absolute path" ;;
    esac
    if [ ! -f "$TERMINUS_INSTALL_CA_BUNDLE" ] || ! cp -- "$TERMINUS_INSTALL_CA_BUNDLE" "$WORK/ca.pem" 2>/dev/null; then
        fail "TERMINUS_INSTALL_CA_BUNDLE names no readable file"
    fi
    pem_certificates_only "$WORK/ca.pem" \
        || fail "TERMINUS_INSTALL_CA_BUNDLE must hold PEM certificates only (no private key, no other block)"
    CA_BUNDLE="$WORK/ca.pem"
    say "Note: TERMINUS_INSTALL_CA_BUNDLE is set: the instance, the registry and an overridden index are checked against it."
fi

# --- the node already here, if any ------------------------------------------------------------------------------------
saved=''
saved_from=''
ENROLLED=0
if [ -f "$STATE/node.json" ]; then
    saved=$(sed -n 's/.*"control_plane_url"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$STATE/node.json" | head -n 1)
    saved_from="$STATE/node.json"
elif [ -f "$SETTINGS" ]; then
    saved=$(sed -n 's/^TERMINUS_NODE_CONTROL_PLANE_URL=["'\'']\{0,1\}\([^"'\'']*\)["'\'']\{0,1\}$/\1/p' "$SETTINGS" | head -n 1)
    saved_from=$SETTINGS
fi
while :; do
    case "$saved" in
    */) saved=${saved%/} ;;
    *) break ;;
    esac
done
if [ -f "$STATE/credential" ]; then
    ENROLLED=1
fi
if [ "$UPDATE" = 1 ]; then
    # A directory that holds no node is refused: an update keeps the settings and the credential it finds there.
    if [ ! -d "$STATE" ] || [ ! -f "$SETTINGS" ] || [ -z "$saved" ] || [ "$ENROLLED" != 1 ]; then
        fail "there is no joined node in $DIR to update (its settings $SETTINGS, its state $STATE and its credential must be there). Add the cluster account with the app's line instead."
    fi
    INSTANCE=$saved
    check_instance
    say "Updating the node of $INSTANCE ($saved_from)."
elif [ -n "$saved_from" ]; then
    if [ "$saved" != "$INSTANCE" ]; then
        fail "the node in $DIR already belongs to another instance: $saved_from names ${saved:-no instance}, and this line is for $INSTANCE. Use that instance's line, or name another directory with --dir."
    fi
    say "The node in $DIR already belongs to $INSTANCE ($saved_from): resuming."
fi
step "3. Apptainer and the network"
# Apptainer is the site's (decision 5): /usr/bin/apptainer, or the path --apptainer names; absolute, owned by root and
# writable by no one else, as each directory above it and, for a link, its target and the target's directories.
if [ -n "$APPTAINER" ]; then
    :
elif [ -f "$SETTINGS" ]; then
    # An update, or a run again, keeps the settings: the Apptainer they name (setup --cluster wrote it), else the
    # default.
    APPTAINER=$(sed -n 's/^TERMINUS_NODE_APPTAINER=["'\'']\{0,1\}\([^"'\'']*\)["'\'']\{0,1\}$/\1/p' "$SETTINGS" | head -n 1)
    [ -n "$APPTAINER" ] || APPTAINER=$DEFAULT_APPTAINER
else
    APPTAINER=$DEFAULT_APPTAINER
fi
case "$APPTAINER" in
/*) ;;
*) usage_fail "--apptainer must be an absolute path (the site's apptainer, such as the one 'module load apptainer' puts on the path: command -v apptainer)" ;;
esac
case "$APPTAINER" in
*[!A-Za-z0-9._/+@-]*) usage_fail "--apptainer holds a character this script does not take in a path (letters, digits and . _ / + @ - only)" ;;
esac
[ -x "$APPTAINER" ] || fail "there is no apptainer at $APPTAINER. The node needs the site's Apptainer 1.3 or newer: name it with --apptainer <path> (try: module load apptainer; command -v apptainer)"
untrusted=$(not_root_held "$APPTAINER")
if [ -z "$untrusted" ]; then
    resolved=$(readlink -f -- "$APPTAINER" 2>/dev/null || true)
    [ -n "$resolved" ] || fail "the path $APPTAINER cannot be resolved"
    untrusted=$(not_root_held "$resolved")
fi
[ -z "$untrusted" ] \
    || fail "Apptainer at $APPTAINER is not root's alone: $untrusted is not owned by root, or others than root may write it. The node runs only an Apptainer the site installed (owned by root, as its directories)."
# Started through env, as every other command this script runs: the path is checked above and holds no '='.
apptainer_line=$(env "$APPTAINER" --version 2>/dev/null | head -n 1 || true)
apptainer_version=$(apptainer_release "$apptainer_line")
[ -n "$apptainer_version" ] \
    || fail "$APPTAINER is not Apptainer: its --version says '${apptainer_line:-nothing}', not 'apptainer version <x.y>'. The node needs the site's Apptainer 1.3 or newer (SingularityCE is not Apptainer)."
apptainer_new_enough "$apptainer_version" \
    || fail "Apptainer at $APPTAINER is $apptainer_version; the node needs 1.3 or newer"
say "Apptainer: $APPTAINER, $apptainer_version, root's."
# User namespaces, as the node's own check reads them (backend/node/setup.py's check_user_namespaces).
max_namespaces=$(read_number /proc/sys/user/max_user_namespaces)
[ "$max_namespaces" != 0 ] \
    || fail "user namespaces are off here (user.max_user_namespaces is 0), and Apptainer runs a job without root only in one. Ask the site to turn them on."
[ "$(read_number /proc/sys/kernel/unprivileged_userns_clone)" != 0 ] \
    || fail "unprivileged user namespaces are off here (kernel.unprivileged_userns_clone is 0). Ask the site to turn them on."
if [ "$(read_number /proc/sys/kernel/apparmor_restrict_unprivileged_userns)" = 1 ]; then
    say "User namespaces: available; AppArmor restricts them, so Apptainer needs its AppArmor profile (the site's)."
else
    say "User namespaces: available."
fi

reachable "$INSTANCE/" "the instance" overridable
reachable "https://$REGISTRY/v2/" "the registry" overridable
reachable "$(url_origin "$UV_URL")" "GitHub (uv)"
if [ "$INDEX" = "$DEFAULT_INDEX" ]; then
    reachable "$INDEX" "the Python package index"
else
    reachable "$INDEX" "the Python package index" overridable
fi
say "Network: the instance, the registry, GitHub and the package index answer."

if [ "$ENROLLED" = 1 ]; then
    say "The node already holds its credential: the join code is not needed again."
    if [ -n "$JOIN" ]; then
        # The final review's finding 2: a second cluster account's line run into the first one's directory. The code
        # itself is never printed.
        say "This line's join code was not used: the node in $DIR already belongs to a cluster account. If this line is"
        say "for another cluster account, run it again with another directory (--dir <dir>)."
    fi
    JOIN=''
elif [ -z "$JOIN" ]; then
    [ -t 0 ] || usage_fail "the join code is required (the app's line gives it: TERMINUS_JOIN=<code>)"
    # The echo goes off before the prompt shows: nothing typed after it is echoed.
    stty -echo 2>/dev/null || true
    printf 'The join code from the app (it is not shown as you type): '
    read -r JOIN || JOIN=''
    stty echo 2>/dev/null || true
    printf '\n'
    case "$JOIN" in
    '' | *[!A-Za-z0-9._~-]*) usage_fail "the join code is malformed (it is not shown); copy the app's line again" ;;
    esac
fi

images_held() {
    # Every image this version pins is held: its file is in the node's image directory and the install's record (setup
    # writes it) expects that digest.
    [ "$ENROLLED" = 1 ] || return 1
    expected=$(sed -n 's/.*"expected": {\([^}]*\)}.*/\1/p' "$STATE/install.json" 2>/dev/null | head -n 1)
    for pinned in "preflight $IMAGE_PREFLIGHT" "compute $IMAGE_COMPUTE" "agent $IMAGE_AGENT"; do
        case "$expected" in
        *"\"${pinned%% *}\": \"${pinned#* }\""*) ;;
        *) return 1 ;;
        esac
        [ -s "$STATE/images/runtime-${pinned%% *}.sif" ] || return 1
    done
}
free_kib=$(df -Pk "$DIR" | awk 'NR == 2 { print $4 }')
case "$free_kib" in '' | *[!0-9]*) free_kib=0 ;; esac
free_mib=$((free_kib / 1024))
if images_held; then
    [ "$free_kib" -ge "$MIN_HELD_DISK_KIB" ] \
        || fail "the node needs 4 GiB free in $DIR, its runtime images being held; there are ${free_mib} MiB. Free some space there (or in your quota) and run this again."
else
    [ "$free_kib" -ge "$MIN_DISK_KIB" ] \
        || fail "the node needs 20 GiB free in $DIR for the runtime images; there are ${free_mib} MiB. Free some space there (or in your quota) and run this again."
fi
say "Disk space: enough (your quota must hold as much)."

# --- 4. the downloads, all checked before anything is installed --------------------------------------------------------
step "4. Downloading and checking"
NEED_UV=1
if [ -x "$UV_DIR/uv" ] && [ -f "$UV_DIR/.tarball-sha256" ] && [ "$(cat "$UV_DIR/.tarball-sha256")" = "$UV_SHA256" ]; then
    NEED_UV=0
    say "uv $UV_VERSION: installed, kept."
else
    fetch_pinned "$UV_URL" "$WORK/uv.tar.gz" "$UV_SHA256" "uv $UV_VERSION"
    say "uv $UV_VERSION: checked."
fi
NEED_NODE=1
INSTALLED_MARK="$WHEEL_SHA256 $REQUIREMENTS_SHA256"
if [ -x "$VENV/bin/terminus-node" ] && [ -f "$VENV/.terminus-install" ] \
    && [ "$(cat "$VENV/.terminus-install")" = "$INSTALLED_MARK" ]; then
    NEED_NODE=0
    say "The node $VERSION: installed, kept."
else
    fetch_blob "$REQUIREMENTS_SHA256" "$WORK/$REQUIREMENTS_NAME" "the node's requirements ($REQUIREMENTS_NAME)"
    fetch_blob "$WHEEL_SHA256" "$WORK/$WHEEL_NAME" "the node's wheel ($WHEEL_NAME)"
    say "The node's requirements and wheel: checked."
fi
if [ -n "$REGISTRY_HEADER" ]; then rm -f "$REGISTRY_HEADER"; fi

# --- 5. uv, Python and the node ---------------------------------------------------------------------------------------
step "5. The node $VERSION"
# uv's cache and its Pythons stay inside the directory (the quota's, not the home's); no configuration file of the
# member's is read (UV_NO_CONFIG).
UV="$UV_DIR/uv"
UV_CACHE="$DIR/.cache/uv"
if [ "$NEED_UV" = 1 ]; then
    mkdir -p "$WORK/uv" "$UV_DIR"
    tar -xzf "$WORK/uv.tar.gz" -C "$WORK/uv" --strip-components=1 --no-same-owner
    rm -f "$UV"
    cp -- "$WORK/uv/uv" "$UV"
    chmod 0755 "$UV"
    printf '%s\n' "$UV_SHA256" >"$UV_DIR/.tarball-sha256"
    say "uv $UV_VERSION: installed in $UV_DIR."
fi
if [ "$NEED_NODE" = 1 ]; then
    rm -rf "$VENV"
    # uv checks the Python it downloads against its own pinned digests; --no-bin: no python in ~/.local/bin.
    env UV_NO_CONFIG=1 UV_CACHE_DIR="$UV_CACHE" UV_PYTHON_INSTALL_DIR="$DIR/python" \
        "$UV" python install --no-bin "$PYTHON_VERSION"
    env UV_NO_CONFIG=1 UV_CACHE_DIR="$UV_CACHE" UV_PYTHON_INSTALL_DIR="$DIR/python" \
        "$UV" venv --python "$PYTHON_VERSION" --python-preference only-managed "$VENV"
    # --no-build: a pinned hash installs a wheel only; no package's build code runs.
    if [ -n "$CA_BUNDLE" ] && [ "$INDEX" != "$DEFAULT_INDEX" ]; then
        env UV_NO_CONFIG=1 UV_CACHE_DIR="$UV_CACHE" SSL_CERT_FILE="$CA_BUNDLE" \
            "$UV" pip install --python "$VENV/bin/python" --require-hashes --no-build --index-url "$INDEX" \
            -r "$WORK/$REQUIREMENTS_NAME"
    else
        env UV_NO_CONFIG=1 UV_CACHE_DIR="$UV_CACHE" \
            "$UV" pip install --python "$VENV/bin/python" --require-hashes --no-build --index-url "$INDEX" \
            -r "$WORK/$REQUIREMENTS_NAME"
    fi
    env UV_NO_CONFIG=1 UV_CACHE_DIR="$UV_CACHE" \
        "$UV" pip install --python "$VENV/bin/python" --no-deps --no-build --no-index "$WORK/$WHEEL_NAME"
    [ -x "$VENV/bin/terminus-node" ] || fail "the node's wheel installed no terminus-node command"
    printf '%s\n' "$INSTALLED_MARK" >"$VENV/.terminus-install"
    say "The node $VERSION: installed in $VENV."
fi
ln -sfn "$VERSION" "$DIR/current"
say "$DIR/current -> $VERSION."
CA_NODE=''
if [ -n "$CA_BUNDLE" ]; then
    CA_NODE="$DIR/install-ca.pem"
    cp -- "$CA_BUNDLE" "$CA_NODE"
fi
# Nothing the node runs from is writable but by the member.
for installed in "$VENV" "$DIR/uv" "$DIR/python"; do
    [ ! -d "$installed" ] || chmod -R go-w "$installed"
done

# --- 6. setup --cluster: the questions, the settings, the join, the checks and the start -------------------------------
step "6. Setup: the questions, the join and the checks"
# Run directly, as the member, on this terminal: setup asks its questions on /dev/tty while the join code keeps its
# standard input. The caller's environment is kept (the scheduler's commands on PATH, LSF_ENVDIR), less the variables
# unset above.
run_setup() {
    set -- setup --cluster --dir "$DIR" --settings-file "$SETTINGS" --instance "$INSTANCE" \
        --expect "preflight=$IMAGE_PREFLIGHT" --expect "compute=$IMAGE_COMPUTE" --expect "agent=$IMAGE_AGENT"
    # The exact Apptainer checked above, always: setup saves this one and looks for no other.
    set -- "$@" --apptainer "$APPTAINER"
    if [ "$REGISTRY" != "$REGISTRY_HOST" ]; then
        set -- "$@" --registry "oras://$REGISTRY/$REGISTRY_PREFIX"
    fi
    if [ -n "$CA_NODE" ]; then
        set -- "$@" --ca-bundle "$CA_NODE"
    fi
    if [ "$ASSUME_YES" = 1 ]; then
        set -- "$@" --yes
    fi
    if [ "$ENROLLED" = 1 ]; then
        "$NODE_BIN" "$@" </dev/null
    else
        # The single-use code goes through a pipe to setup's standard input (`--join -`): printf is a builtin, so no
        # process's arguments hold it; setup reads that one line only.
        printf '%s\n' "$JOIN" | "$NODE_BIN" "$@" --join -
    fi
}
status=0
run_setup || status=$?
JOIN=''
if [ "$status" = "$EXIT_CODE_REFUSED" ]; then
    printf 'terminus-cluster: the instance refused the join code: it is spent or has expired. Make a new line in the app (Compute, Add a machine, An account on a cluster) and run it.\n' >&2
    exit "$EXIT_CODE_REFUSED"
fi
[ "$status" = 0 ] || fail "terminus-node setup --cluster stopped (exit $status); its message is above. Run this line again once it is fixed: what is done is kept."

# --- 7. the node's user service -----------------------------------------------------------------------------------------
step "7. The node's service"
# Only the member's own user manager (systemctl --user); setup --cluster wrote and started the unit where lingering is on.
# One home holds one terminus-node.service: it is this node's only when it names this directory's settings file (the
# final review's finding 2); another directory's node keeps it, and nothing here restarts it.
unit_settings=$(systemctl --user show "$UNIT" --property=Environment 2>/dev/null \
    | sed -n '/^Environment=/s/.*TERMINUS_NODE_SETTINGS_FILE=\([^ ]*\).*/\1/p' | head -n 1 || true)
if [ "$unit_settings" = "$SETTINGS" ] && systemctl --user is-enabled --quiet "$UNIT" 2>/dev/null; then
    if [ "$UPDATE" = 1 ]; then
        systemctl --user restart "$UNIT" || fail "systemctl --user restart $UNIT failed; its message is above"
        say "$UNIT (your user service): restarted on $VERSION."
    elif systemctl --user is-active --quiet "$UNIT" 2>/dev/null; then
        say "$UNIT (your user service) runs."
    else
        say "$UNIT (your user service) is set up but not running: setup's lines above say why."
    fi
elif [ -n "$unit_settings" ] || systemctl --user is-enabled --quiet "$UNIT" 2>/dev/null; then
    say "$UNIT (your user service) is another node's: it names ${unit_settings:-no settings file of $DIR}, not"
    say "$SETTINGS. It is left as it is: not restarted, not stopped. This node runs as no service here. Run it in a"
    say "terminal that stays open, without drafts:  env -u PYTHONPATH -u PYTHONHOME TERMINUS_NODE_SETTINGS_FILE=$SETTINGS $NODE_BIN run"
else
    say "The node is set up but runs as no service here (setup's lines above say why). Run it in a terminal that stays"
    say "open, without drafts:  env -u PYTHONPATH -u PYTHONHOME TERMINUS_NODE_SETTINGS_FILE=$SETTINGS $NODE_BIN run"
fi

step "Done"
say "The node $VERSION is installed in $DIR for $INSTANCE. The app shows this cluster account under My machines."
say "Setup's lines above say whether drafts run on this login node and which login node the node keeps. See them"
say "again with:  env -u PYTHONPATH -u PYTHONHOME TERMINUS_NODE_SETTINGS_FILE=$SETTINGS $NODE_BIN doctor"
exit
}
