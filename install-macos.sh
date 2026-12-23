#!/bin/bash

# macOS-specific dotfiles installation
set -e

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$SCRIPT_DIR"

# Source common scripts
source "$SCRIPT_DIR/scripts/common/colors.sh"
source "$SCRIPT_DIR/scripts/common/arguments.sh"
source "$SCRIPT_DIR/scripts/clean/nvim.sh"

# Parse arguments
parse_args "$@"

echo "Installing macOS dotfiles..."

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

# Ensure brew is in PATH (install-packages.sh runs as a subprocess, so its PATH changes don't propagate)
if [ -x /opt/homebrew/bin/brew ]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
fi

# Set Homebrew's zsh as default shell
set_default_shell_to_brew_zsh() {
    BREW_ZSH=$(brew --prefix)/bin/zsh
    CURRENT_SHELL=$(dscl . -read ~/ UserShell | awk '{print $2}')

    if [ "$CURRENT_SHELL" != "$BREW_ZSH" ]; then
        echo "Setting Homebrew's zsh as default shell..."
        if ! grep -Fxq "$BREW_ZSH" /etc/shells; then
            echo "$BREW_ZSH" | sudo tee -a /etc/shells
        fi
        chsh -s "$BREW_ZSH"
    fi
}

set_default_shell_to_brew_zsh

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

    # Find all files/dirs in the package and check for broken symlinks at target
    find "$pkg_dir" -mindepth 1 | while read -r src; do
        # Get the relative path from package dir
        local rel_path="${src#$pkg_dir/}"
        local target="$HOME/$rel_path"

        # Check if target is a broken symlink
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

# Detect if running on Home Assistant server (mac mini)
detect_server_environment() {
    local server_ip="192.168.30.10"
    # Primary: Check if we have the server IP
    if ifconfig | grep -q "$server_ip"; then
        return 0
    fi
    # Fallback: Check if homeassistant container is running locally
    if docker ps --format "{{.Names}}" 2>/dev/null | grep -q "homeassistant"; then
        return 0
    fi
    return 1
}

# macOS-specific packages
MACOS_PACKAGES=(
    zsh-macos
    yabai
    ghostty
    bin-macos
)

# Detect server and add appropriate opencode packages
if detect_server_environment; then
    echo "Server environment detected - using local Home Assistant configuration"
    # On server: stow both shared and server-specific (overlay)
    MACOS_PACKAGES+=(opencode opencode-server zsh-macos-server)
else
    echo "Client environment detected - using SSH-based Home Assistant configuration"
    # On client: only shared opencode
    MACOS_PACKAGES+=(opencode)
fi

# Keep every target directory real before Stow creates links inside it.
"$SCRIPT_DIR/scripts/create-subfolders.sh" "${SHARED_PACKAGES[@]}" "${MACOS_PACKAGES[@]}"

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

# Stow macOS-specific packages
for pkg in "${MACOS_PACKAGES[@]}"; do
    if [ -d "$pkg" ]; then
        cleanup_broken_symlinks "$pkg"
        echo "  Stowing $pkg (macOS-specific)..."
        if git -C "$SCRIPT_DIR" ls-files -s -- "$pkg" | grep -q '^160000 '; then
            stow -t ~ -R --adopt --override='.*' "$pkg"
        else
            stow -t ~ -R --no-folding --adopt --override='.*' "$pkg"
        fi
    fi
done

# Preserve local changes; do not reset the checkout after Stow.

# Apply macOS settings
if [ "$MACOS_SETTINGS" = true ]; then
    echo "Applying macOS settings..."
    "$SCRIPT_DIR/scripts/macos/set-macos-settings.sh"
elif [ -z "$MACOS_SETTINGS" ]; then
    if confirm_prompt "Apply macOS settings (dock, key repeat, trackpad)?"; then
        "$SCRIPT_DIR/scripts/macos/set-macos-settings.sh"
    fi
fi

# Desk setup only: switches the LG monitors together with the USB switch
if confirm_prompt "Install monitor-switch (LG monitors + USB switch desk setup)?"; then
    "$SCRIPT_DIR/scripts/macos/monitor-switch/install.sh"
fi

# Agent skills are managed separately with GNU Stow from agent-config.

echo "macOS dotfiles installation complete!"

