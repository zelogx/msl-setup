################################################################################
# Zelogx™ Multi-Project Secure Lab Setup
#
# © 2025 Zelogx. Zelogx™ and the Zelogx logo are trademarks
# of the Zelogx Project. All other marks are property of their respective owners.
#
# Filename: lib/netconfig/__init__.py
# Purpose: Network configuration logic of 00_configNetwork.sh, independent of
#          the screen (docs/specs/00_configNetwork_current_spec.md, chapter 10)
#
# Notes:
#   - Standard library only (python3 of Proxmox VE 9)
#   - Modules: items (items and defaults), host (host facts, existing
#     networks), propose (proposals), derive (derived values), rules (input
#     checks), envfile (.env read / write), editor (state and operations of
#     the editor; the screen is lib/netconfig_ui)
################################################################################
