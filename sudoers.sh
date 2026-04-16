#!/bin/bash
# sudoers manager: interactive add/remove with smart single-user handling & CLI flags
# Works on Debian/Ubuntu (sudo group) and falls back to wheel if needed.

set -u

# ---------- Config / Utilities ----------

detect_sudo_group() {
  if getent group sudo >/dev/null 2>&1; then
    echo "sudo"
  elif getent group wheel >/dev/null 2>&1; then
    echo "wheel"
  else
    # default to sudo, though it's unusual to miss both
    echo "sudo"
  fi
}

SUDO_GROUP="$(detect_sudo_group)"

get_users() {
  # Normal, login users (UID >= 1000; exclude nobody)
  # Adjust threshold if your distro starts normal users at 1000 vs 1001
  awk -F: '$3 >= 1000 && $1 != "nobody" {print $1}' /etc/passwd
}

get_all_users() {
  # All user names (for "did you mean")
  getent passwd | awk -F: '{print $1}'
}

get_sudoers() {
  getent group "$SUDO_GROUP" | awk -F: '{print $4}' | tr ',' '\n' | sed '/^$/d'
}

user_exists() {
  id "$1" >/dev/null 2>&1
}

in_sudo_group() {
  id -nG "$1" 2>/dev/null | grep -qw "$SUDO_GROUP"
}

to_lower() {
  tr '[:upper:]' '[:lower:]'
}

yes_no_prompt() {
  # loops until recognized yes/no or exit/q/quit; prints "yes" or "no" and returns 0
  local prompt="$1" ans lower
  while true; do
    read -r -p "$prompt " ans || return 1
    lower="$(echo "$ans" | to_lower | xargs)"
    case "$lower" in
      y|ye|yes|yeah|yea|1) echo "yes"; return 0 ;;
      n|no|nope|non|2)     echo "no";  return 0 ;;
      q|quit|exit)         echo "no";  return 0 ;;
      *) echo "Please answer yes (y/yes/1) or no (n/no/2), or 'q' to quit." ;;
    esac
  done
}

normalize_action() {
  # map lots of variants to "add" or "remove"
  local a="$(echo "$1" | to_lower | xargs)"
  case "$a" in
    a|add|adduser|add-user|create|new) echo "add" ;;
    r|rem|remove|delete|del|rm)        echo "remove" ;;
    *) echo "" ;;
  esac
}

similar_user() {
  # try prefix, then contains, among all users
  local input="$1"
  get_all_users | grep -iE "^${input}" | head -n 1 || \
  get_all_users | grep -iE "${input}" | head -n 1
}

per_page_count() {
  local lines
  lines=$(tput lines 2>/dev/null || echo 24)
  local n=$((lines - 7))
  (( n < 5 )) && n=5
  echo "$n"
}

# ---------- Actions ----------

add_user() {
  local u="$1"
  if ! user_exists "$u"; then
    local s; s="$(similar_user "$u" || true)"
    if [[ -n "${s:-}" ]]; then
      echo "❌ User '$u' does not exist. Did you mean: $s ?"
    else
      echo "❌ User '$u' does not exist."
    fi
    return 1
  fi
  if in_sudo_group "$u"; then
    echo "ℹ️  User '$u' is already on the $SUDO_GROUP group."
    return 0
  fi
  if sudo usermod -aG "$SUDO_GROUP" "$u"; then
    echo "✅ Added '$u' to sudoer's list ($SUDO_GROUP)."
    return 0
  else
    echo "❌ Failed to add '$u' to $SUDO_GROUP."
    return 1
  fi
}

remove_user() {
  local u="$1"
  if ! user_exists "$u"; then
    echo "❌ User '$u' does not exist."
    return 1
  fi
  if ! in_sudo_group "$u"; then
    echo "ℹ️  User '$u' is not in $SUDO_GROUP."
    return 0
  fi
  if sudo gpasswd -d "$u" "$SUDO_GROUP"; then
    echo "✅ Removed '$u' from sudoer's list ($SUDO_GROUP)."
    return 0
  else
    echo "❌ Failed to remove '$u' from $SUDO_GROUP."
    return 1
  fi
}

# ---------- Menus (with paging) ----------

choose_user_add() {
  # Show all normal users; number only those NOT in sudoers; sudoers are shown as "(sudoer)" without a number
  mapfile -t all < <(get_users)
  mapfile -t sud < <(get_sudoers)

  # candidates to add (non-sudoers)
  local candidates=()
  for u in "${all[@]}"; do
    if printf '%s\0' "${sud[@]}" | grep -Fzxq "$u"; then
      : # skip, they are sudoer
    else
      candidates+=("$u")
    fi
  done

  if ((${#all[@]} == 0)); then
    echo "❌ No normal users found."
    return 1
  fi

  # If only one candidate exists, confirm and return it
  if ((${#candidates[@]} == 1)); then
    local only="${candidates[0]}"
    local ans; ans=$(yes_no_prompt "Only one eligible user: $only. Add to sudoers? (y/n)") || return 1
    [[ "$ans" == "yes" ]] || return 1
    printf '%s\n' "$only"
    return 0
  fi

  # If no candidates, inform and bail
  if ((${#candidates[@]} == 0)); then
    echo "Everyone is already a sudoer. Nothing to add."
    return 1
  fi

  local per_page; per_page="$(per_page_count)"
  local total="${#all[@]}"
  local start=0

  while true; do
    echo "Select user to add to sudoers:"
    local end=$(( start + per_page - 1 ))
    (( end >= total - 1 )) && end=$(( total - 1 ))

    # print the page
    for ((i=start; i<=end; i++)); do
      local u="${all[i]}"
      # Find number if candidate
      local num=""
      for idx in "${!candidates[@]}"; do
        if [[ "${candidates[idx]}" == "$u" ]]; then
          num="$((idx+1))"
          break
        fi
      done
      if [[ -n "$num" ]]; then
        echo "$num: $u"
      else
        echo "   $u (sudoer)"
      fi
    done

    # prompt
    echo "n: next page, p: prev page, x: cancel"
    read -r -p "Choice (number/x): " choice
    case "$(echo "$choice" | to_lower | xargs)" in
      n) (( end < total - 1 )) && start=$(( start + per_page )) ;;
      p) (( start > 0 )) && start=$(( start - per_page )); (( start < 0 )) && start=0 ;;
      x|q|quit|exit) return 1 ;;
      ''|*[!0-9]*)
         echo "Enter a number for a non-sudoer user, or n/p/x."
         ;;
      *)
        local nchoice="$choice"
        if (( nchoice >= 1 && nchoice <= ${#candidates[@]} )); then
          printf '%s\n' "${candidates[nchoice-1]}"
          return 0
        else
          echo "Invalid number."
        fi
        ;;
    esac
    echo
  done
}

choose_user_remove() {
  mapfile -t sud < <(get_sudoers)

  if ((${#sud[@]} == 0)); then
    echo "No users are in $SUDO_GROUP. Nothing to remove."
    return 1
  fi

  if ((${#sud[@]} == 1)); then
    local only="${sud[0]}"
    local ans; ans=$(yes_no_prompt "Only one sudoer: $only. Remove from sudoers? (y/n)") || return 1
    [[ "$ans" == "yes" ]] || return 1
    printf '%s\n' "$only"
    return 0
  fi

  local per_page; per_page="$(per_page_count)"
  local total="${#sud[@]}"
  local start=0

  while true; do
    echo "Select user to remove from sudoers:"
    local end=$(( start + per_page - 1 ))
    (( end >= total - 1 )) && end=$(( total - 1 ))

    for ((i=start; i<=end; i++)); do
      echo "$((i+1)): ${sud[i]}"
    done

    echo "n: next page, p: prev page, x: cancel"
    read -r -p "Choice (number/x): " choice
    case "$(echo "$choice" | to_lower | xargs)" in
      n) (( end < total - 1 )) && start=$(( start + per_page )) ;;
      p) (( start > 0 )) && start=$(( start - per_page )); (( start < 0 )) && start=0 ;;
      x|q|quit|exit) return 1 ;;
      ''|*[!0-9]*)
         echo "Enter a number, or n/p/x."
         ;;
      *)
        local nchoice="$choice"
        if (( nchoice >= 1 && nchoice <= total )); then
          printf '%s\n' "${sud[nchoice-1]}"
          return 0
        else
          echo "Invalid number."
        fi
        ;;
    esac
    echo
  done
}

# ---------- Smart single-user flow ----------

single_user_flow() {
  # There is exactly one normal user on the system
  local u="$1"
  if in_sudo_group "$u"; then
    echo "There is only one person on the system ($u),"
    echo "this person is on the sudoer's list; do you want to remove them? y/n"
    local ans; ans=$(yes_no_prompt ">") || return 1
    if [[ "$ans" == "yes" ]]; then
      remove_user "$u" && echo "Removed ($u) from sudoer's list."
    else
      echo "No changes made."
    fi
  else
    echo "There is only one person on the system ($u),"
    echo "this person is not on the sudoer's list; do you want to add them? y/n"
    local ans; ans=$(yes_no_prompt ">") || return 1
    if [[ "$ans" == "yes" ]]; then
      add_user "$u" && echo "Added ($u) to sudoer's list."
    else
      echo "No changes made."
    fi
  fi
}

# ---------- CLI flags ----------

# Accept either "-a USER" or "-a --USER" (as per your example), likewise for -r
if [[ "${1:-}" == "-a" ]]; then
  u="${2:-}"
  u="${u#--}"
  [[ -z "$u" ]] && { echo "Usage: $0 -a USER"; exit 1; }
  add_user "$u"
  exit $?
elif [[ "${1:-}" == "-r" ]]; then
  u="${2:-}"
  u="${u#--}"
  [[ -z "$u" ]] && { echo "Usage: $0 -r USER"; exit 1; }
  remove_user "$u"
  exit $?
fi

# ---------- Interactive main ----------

# First, detect if there is exactly one normal user and handle that case up-front.
mapfile -t _all_users < <(get_users)
if ((${#_all_users[@]} == 1)); then
  single_user_flow "${_all_users[0]}"
  exit $?
fi

# Otherwise, general interactive flow
echo "Do you want to add or remove a user from the sudoers list? (add/remove)"
read -r action
action="$(normalize_action "${action:-}")"
if [[ -z "$action" ]]; then
  echo "❌ Invalid option. Please type 'add' or 'remove'."
  exit 1
fi

case "$action" in
  add)
    while true; do
      user_to_add="$(choose_user_add)" || break
      add_user "$user_to_add"
      local ans; ans=$(yes_no_prompt "Add another? (y/n)") || break
      [[ "$ans" == "yes" ]] || break
      echo
    done
    ;;
  remove)
    while true; do
      user_to_remove="$(choose_user_remove)" || break
      remove_user "$user_to_remove"
      local ans; ans=$(yes_no_prompt "Remove another? (y/n)") || break
      [[ "$ans" == "yes" ]] || break
      echo
    done
    ;;
esac