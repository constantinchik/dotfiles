#!/bin/bash

# Linux-specific dotfiles installation
set -e

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$SCRIPT_DIR"

# Source common scripts
source "$SCRIPT_DIR/scripts/common/colors.sh"
source "$SCRIPT_DIR/scripts/common/arguments.sh"
source "$SCRIPT_DIR/scripts/clean/nvim.sh"

# Parse arguments
parse_args "$@"

echo "Installing Linux dotfiles..."

# Clean if requested
if [ "$CLEAN_RUN" = true ]; then
    clean_nvim
fi

# Backup existing configs
echo "Backing up existing configs..."
"$SCRIPT_DIR/scripts/backup-configs.sh"

# Install packages
echo "Installing packages..."
"$SCRIPT_DIR/scripts/packages/install-packages.sh"

# Set zsh as default shell
if [ "$SHELL" != "$(which zsh)" ]; then
    echo "Setting zsh as default shell..."
    chsh -s "$(which zsh)"
fi

# Install VS Code extensions
"$SCRIPT_DIR/scripts/vscode/install-extensions.sh"

# Claude configuration is managed separately in the private agent-config package.

# Clean up broken symlinks that would conflict with stow
cleanup_broken_symlinks() {
    local pkg="$1"
    local pkg_dir="$SCRIPT_DIR/$pkg"

    if [ ! -d "$pkg_dir" ]; then
        return
    fi

    find "$pkg_dir" -mindepth 1 | while read -r src; do
        local rel_path="${src#$pkg_dir/}"
        local target="$HOME/$rel_path"

        if [ -L "$target" ] && [ ! -e "$target" ]; then
            echo -e "  ${YELLOW}Removing broken symlink:${NC} $target"
            rm "$target"
        fi
    done
}

echo "Stowing dotfiles packages..."

# Shared packages (cross-platform)
SHARED_PACKAGES=(
    zsh
    nvim
    kitty
    lazygit
    tmux
    vscode
    misc
    yazi
    opencode
    bin
    btop
)

# Linux-specific packages
LINUX_PACKAGES=(
    zsh-linux
    bin-linux
)

# Keep every target directory real before Stow creates links inside it.
"$SCRIPT_DIR/scripts/create-subfolders.sh" "${SHARED_PACKAGES[@]}" "${LINUX_PACKAGES[@]}"

# Stow shared packages
for pkg in "${SHARED_PACKAGES[@]}"; do
    if [ -d "$pkg" ]; then
        cleanup_broken_symlinks "$pkg"
        echo "  Stowing $pkg..."
        if git -C "$SCRIPT_DIR" ls-files -s -- "$pkg" | grep -q '^160000 '; then
            stow -t ~ -R --adopt --override='.*' "$pkg"
        else
            stow -t ~ -R --no-folding --adopt --override='.*' "$pkg"
        fi
    fi
done

# Stow Linux-specific packages
for pkg in "${LINUX_PACKAGES[@]}"; do
    if [ -d "$pkg" ]; then
        cleanup_broken_symlinks "$pkg"
        echo "  Stowing $pkg (Linux-specific)..."
        if git -C "$SCRIPT_DIR" ls-files -s -- "$pkg" | grep -q '^160000 '; then
            stow -t ~ -R --adopt --override='.*' "$pkg"
        else
            stow -t ~ -R --no-folding --adopt --override='.*' "$pkg"
        fi
    fi
done

# Preserve local changes; do not reset the checkout after Stow.

# Enable SSH server (idempotent)
if command -v systemctl &> /dev/null; then
    if ! systemctl is-active --quiet ssh 2>/dev/null; then
        echo "Enabling SSH server..."
        sudo systemctl enable ssh --now 2>/dev/null || echo "Note: SSH setup requires sudo. Run: sudo systemctl enable ssh --now"
    else
        echo "SSH server already running"
    fi
fi

# Setup SSH keys (optional, interactive)
"$SCRIPT_DIR/scripts/setup-ssh-keys.sh"

# Agent skills are managed separately with GNU Stow from agent-config.

echo "Linux dotfiles installation complete!"
