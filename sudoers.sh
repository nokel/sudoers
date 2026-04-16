#!/bin/bash

export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

SUDO_GROUP="sudo"

# --- Ensure root ---
if [[ $EUID -ne 0 ]]; then
  echo "This script must be run as root."
  echo "Run: sudo $0"
  exit 1
fi

# --- Identify real user (who to refresh session for) ---
TARGET_USER="${SUDO_USER:-$LOGNAME}"


to_lower() {
  tr '[:upper:]' '[:lower:]'
}

user_exists() {
  id "$1" &>/dev/null
}

in_sudo_group() {
  id -nG "$1" 2>/dev/null | grep -qw "$SUDO_GROUP"
}

get_users() {
  awk -F: '$3 >= 1000 && $1 != "nobody" {print $1}' /etc/passwd
}

get_sudoers() {
  getent group "$SUDO_GROUP" | awk -F: '{print $4}' | tr ',' '\n' | sed '/^$/d'
}

similar_user() {
  get_users | grep -i "^$1" | head -n 1 || get_users | grep -i "$1" | head -n 1
}

normalize_action() {
  local a
  a="$(echo "$1" | to_lower | xargs)"
  case "$a" in
    a|add|adduser|new|create) echo "add" ;;
    r|remove|rm|del|delete)    echo "remove" ;;
    *) echo "" ;;
  esac
}

yes_no() {
  local ans
  while true; do
    read -r -p "> " ans
    ans="$(echo "$ans" | to_lower | xargs)"
    case "$ans" in
      y|yes|ye|yeah|1) echo "yes"; return ;;
      n|no|nope|2)     echo "no"; return ;;
      q|quit|exit)     echo "no"; return ;;
      *) echo "Enter y/yes or n/no (or q to quit)" ;;
    esac
  done
}

add_user() {
  local u="$1"

  if ! user_exists "$u"; then
    local s
    s="$(similar_user "$u")"
    [[ -n "$s" ]] && echo "User not found. Did you mean: $s ?" || echo "User not found."
    return 1
  fi

  if in_sudo_group "$u"; then
    echo "$u is already a sudoer."
    return 0
  fi

  if /usr/sbin/usermod -aG "$SUDO_GROUP" "$u"; then
    echo "Added '$u' to sudoers list."

    if [[ "$u" == "$TARGET_USER" ]]; then
      echo "Refreshing session for $u..."
      exec newgrp sudo
    fi
  else
    echo "Failed to add user."
  fi
}

remove_user() {
  local u="$1"

  if ! user_exists "$u"; then
    echo "User not found."
    return 1
  fi

  if ! in_sudo_group "$u"; then
    echo "$u is not a sudoer."
    return 0
  fi

  if /usr/bin/gpasswd -d "$u" "$SUDO_GROUP"; then
    echo "Removed '$u' from sudoers list."

    if [[ "$u" == "$TARGET_USER" ]]; then
      echo "Refreshing session for $u..."
      exec newgrp sudo
    fi
  else
    echo "Failed to remove user."
  fi
}


single_user_flow() {
  local u="$1"

  if in_sudo_group "$u"; then
    echo "There is only one person on the system ($u),"
    echo "this user IS a sudoer. Remove them? (y/n)"
    if [[ "$(yes_no)" == "yes" ]]; then
      remove_user "$u"
      echo "Removed ($u) from sudoers list."
    fi
  else
    echo "There is only one person on the system ($u),"
    echo "this user is NOT a sudoer. Add them? (y/n)"
    if [[ "$(yes_no)" == "yes" ]]; then
      add_user "$u"
      echo "Added ($u) to sudoers list."
    fi
  fi
}


if [[ "$1" == "-a" ]]; then
  add_user "${2#--}"
  exit
elif [[ "$1" == "-r" ]]; then
  remove_user "${2#--}"
  exit
fi

mapfile -t USERS < <(get_users)

if [[ ${#USERS[@]} -eq 1 ]]; then
  single_user_flow "${USERS[0]}"
  exit
fi

echo "Do you want to add or remove a user from sudoers? (add/remove)"
read -r action
action="$(normalize_action "$action")"

if [[ -z "$action" ]]; then
  echo "Invalid."
  exit 1
fi

case "$action" in
  add)
    for u in $(get_users); do
      if in_sudo_group "$u"; then
        echo "$u (sudoer)"
      else
        echo "$u"
      fi
    done

    read -r -p "Select user to add: " u
    add_user "$u"
    ;;

  remove)
    echo "Sudoers:"
    get_sudoers | nl

    read -r -p "Select user to remove: " u
    remove_user "$u"
    ;;
esac
