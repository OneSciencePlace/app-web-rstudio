# 40-course.sh - a course's material, from the read-only folder its app
# definition binds at OSP_COURSE_DIR, into the working directory. Sourced by
# entrypoint.sh at every session start; does nothing when nothing is mounted.
#
#   OSP_COURSE_DIR     where the material is mounted (default /course)
#   OSP_SEED_COURSE    1 (default): bring it into the working directory. 0: don't
#   OSP_SEED_LINK_MB   files larger than this many MB (default 10) are linked
#                      to the read-only original instead of copied
#
# A bare Git repository in it (/course/Labs) becomes the folder Labs, and what is
# new in the repository is merged in at each session start: see
# osp-course-update, which anyone can also run in the Terminal.
#
# Everything else is copied: whatever is missing is put there, and nothing that
# exists is overwritten, so a student's edits and results last from one session
# to the next in the same folder (a persistent home), and a deleted file comes
# back. Folders are made as real folders, so programs can write into them.
# Names starting with a dot are skipped.
: "${OSP_COURSE_DIR:=/course}"
: "${OSP_SEED_COURSE:=1}"
: "${OSP_SEED_LINK_MB:=10}"
case $OSP_SEED_LINK_MB in
    ''|*[!0-9]*)
        echo "[course] OSP_SEED_LINK_MB must be a whole number of MB, got '$OSP_SEED_LINK_MB'; using 10" >&2
        OSP_SEED_LINK_MB=10 ;;
esac
export OSP_COURSE_DIR OSP_SEED_COURSE OSP_SEED_LINK_MB

_is_repository() { [ -f "$1/HEAD" ] && [ -d "$1/objects" ] && [ -d "$1/refs" ]; }

_seed_course() {
    local src=$1 dst=$2 limit rel size n_copied=0 n_linked=0 n_failed=0
    local -a skip=(-name '.*')
    for rel in "$src"/*/; do
        rel=${rel%/}
        _is_repository "$rel" && skip+=(-o -path "./${rel##*/}")
    done
    # Nothing but repositories: nothing to copy.
    [ -n "$(cd "$src" && find . -mindepth 1 -maxdepth 1 \( "${skip[@]}" \) -prune -o -print -quit)" ] || return 0
    limit=$(( 10#$OSP_SEED_LINK_MB * 1024 * 1024 ))
    while IFS= read -r rel; do
        rel=${rel#./}
        if [ -e "$dst/$rel" ] || [ -L "$dst/$rel" ]; then
            continue
        elif [ -L "$src/$rel" ] && [ -d "$src/$rel" ]; then
            ln -s "$src/$rel" "$dst/$rel" && n_linked=$((n_linked + 1)) || n_failed=$((n_failed + 1))
        elif [ -d "$src/$rel" ]; then
            mkdir -p "$dst/$rel" || n_failed=$((n_failed + 1))
        else
            size=$(stat -L -c %s "$src/$rel" 2>/dev/null) || size=0
            if [ "$size" -gt "$limit" ]; then
                ln -s "$src/$rel" "$dst/$rel" && n_linked=$((n_linked + 1)) || n_failed=$((n_failed + 1))
            else
                cp -L "$src/$rel" "$dst/$rel" && n_copied=$((n_copied + 1)) || n_failed=$((n_failed + 1))
            fi
        fi
    done < <(cd "$src" && find . -mindepth 1 \( "${skip[@]}" \) -prune -o -print)
    echo "[course] from $src into $dst: $n_copied copied, $n_linked linked, $n_failed failed (existing files kept)"
    [ "$n_failed" -eq 0 ]
}
if [ "$OSP_SEED_COURSE" = 1 ] && [ -d "$OSP_COURSE_DIR" ] \
        && [ -n "$(ls -A "$OSP_COURSE_DIR" 2>/dev/null)" ]; then
    if [ ! -w "$OSP_WORK_DIR" ]; then
        echo "[course] $OSP_WORK_DIR is not writable; the course material is only in $OSP_COURSE_DIR" >&2
    elif _is_repository "$OSP_COURSE_DIR"; then
        echo "[course] $OSP_COURSE_DIR is itself a Git repository: mount it as $OSP_COURSE_DIR/<name>" >&2
    else
        for _r in "$OSP_COURSE_DIR"/*/; do
            _is_repository "${_r%/}" || continue
            /app/osp/osp-course-update || echo "[course] a course repository was not brought in (above)" >&2
            break
        done
        _seed_course "$OSP_COURSE_DIR" "$OSP_WORK_DIR" \
            || echo "[course] some files could not be put in $OSP_WORK_DIR (above)" >&2
    fi
fi
