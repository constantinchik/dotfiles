#!/bin/bash
set -e

# Prepare every directory used by the selected Stow packages. Applications can
# then add files beside the linked dotfiles without writing into this repository.
REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)

prepare_directory() {
    local target="$HOME/$1" source="$REPO_ROOT/$2" source_relative="$2"
    local resolved temporary entry name destination

    mkdir -p "$(dirname "$target")"
    if [ -L "$target" ]; then
        resolved=$(cd "$target" && pwd -P)
        case "$resolved" in
            "$REPO_ROOT"/*)
                source="$resolved"
                source_relative="${resolved#"$REPO_ROOT"/}"
                temporary="${target}.dotfiles-unfold.$$"
                mkdir "$temporary"
                destination="$temporary"
                ;;
            *)
                echo "Cannot prepare $target: symlink points outside $REPO_ROOT" >&2
                return 1
                ;;
        esac
    else
        mkdir -p "$target"
        destination="$target"
    fi

    if [ -d "$source" ]; then
        for entry in "$source"/* "$source"/.[!.]* "$source"/..?*; do
            [ -e "$entry" ] || [ -L "$entry" ] || continue
            name="${entry##*/}"
            if [ -z "$(git -C "$REPO_ROOT" ls-files -- "$source_relative/$name")" ]; then
                if [ -e "$destination/$name" ] || [ -L "$destination/$name" ]; then
                    if [ -f "$entry" ] && [ -f "$destination/$name" ] && cmp -s "$entry" "$destination/$name"; then
                        rm "$entry"
                        continue
                    fi
                    if [ -d "$entry" ] && [ -d "$destination/$name" ] && [ -z "$(ls -A "$entry")" ]; then
                        rmdir "$entry"
                        continue
                    fi
                    echo "Cannot move $entry: $destination/$name already exists" >&2
                    return 1
                fi
                mv "$entry" "$destination/$name"
            fi
        done
    fi

    if [ "$destination" != "$target" ]; then
        rm "$target"
        mv "$temporary" "$target"
    fi
}

for package in "$@"; do
    [ -d "$REPO_ROOT/$package" ] || continue
    while IFS= read -r tracked; do
        relative="${tracked#"$package"/}"
        directory=$(dirname "$relative")
        # A Git submodule is tracked as one entry; keep its directory link intact.
        if [ "$(git -C "$REPO_ROOT" ls-files -s -- "$tracked" | cut -d ' ' -f 1)" != 160000 ] &&
            [ -d "$REPO_ROOT/$tracked" ]; then
            directory="$relative"
        fi
        [ "$directory" = . ] && continue

        current=""
        remaining="$directory"
        while [ -n "$remaining" ]; do
            part="${remaining%%/*}"
            current="${current:+$current/}$part"
            prepare_directory "$current" "$package/$current"
            if [ "$remaining" = "$part" ]; then
                break
            fi
            remaining="${remaining#*/}"
        done
    done < <(git -C "$REPO_ROOT" ls-files -- "$package")
done
