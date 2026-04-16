# Sudoers Manager (Bash Script)

A smart interactive Bash utility for managing Linux sudo users on Debian/Ubuntu systems.

It allows you to:
- Add users to the sudoers list
- Remove users from the sudoers list
- Automatically detect when only one user exists on the system
- Handle fuzzy input and CLI automation
- Paginate long user lists
- Clearly distinguish sudoers from normal users

---

## Features

### Interactive Mode
- Prompts whether you want to **add or remove users**
- Automatically detects and handles:
  - Single-user systems
  - Existing sudoers
  - Empty sudo group states
- Accepts flexible input:
  - `add`, `a`, `create`, `new`, etc.
  - `remove`, `r`, `rm`, `delete`, etc.

### Single User Smart Mode
If only one non-system user exists:
- Automatically detects sudo status
- Prompts directly:
  - Add them to sudoers if they are not already
  - Remove them if they already are
- Accepts flexible responses:
  - Yes: `y`, `yes`, `ye`, `yeah`, `1`
  - No: `n`, `no`, `nope`, `2`
  - Exit: `q`, `quit`, `exit`

### User Listing
- Shows all normal system users
- Marks sudo users as:

User Display

Users read from /etc/passwd (UID >= 1000)
Sudoers marked as: [sudoer]
Already-sudo users cannot be selected in add mode

Example:
nokel [sudoer]

Paging Support

Automatically paginates long lists
Controls:
n = next page
p = previous page
x = exit

CLI MODE

Add user:
./sudoers -a username

Remove user:
./sudoers -r username

Also supports:
./sudoers -a --username
./sudoers -r --username

REQUIREMENTS

Debian/Ubuntu Linux
sudo installed
permissions for:
usermod
gpasswd

INSTALLATION

chmod +x sudoers

Optional:
sudo mv sudoers /usr/local/bin/

USAGE

Interactive:
./sudoers

Add:
./sudoers -a nokel

Remove:
./sudoers -r nokel

HOW IT WORKS

Uses sudo (or wheel) group
Reads users from /etc/passwd
Adds/removes via:
usermod -aG sudo user
gpasswd -d user sudo

SAFETY NOTES

Requires sudo privileges
Does NOT edit /etc/sudoers directly

EXAMPLE OUTPUT

There is only one person on the system (nokel),
this person is not on the sudoers list, do you want to add them? y/n

y

Added (nokel) to sudoers list

LICENSE
Free to use for personal/admin automation.
No warranty provided.
EOF

echo "README.md generated successfully."