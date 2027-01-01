# Ansible Playbooks and Ansible Vault

## 1. Introduction

An Ansible Playbook is the core component of Ansible automation. It is a YAML file that describes the tasks to run on managed hosts.

### 1.1 Why Use Playbooks in DevOps

| Benefit | Description |
|---|---|
| Automation | Automates repetitive tasks such as software installation, configuration and deployment. |
| Configuration management | Keeps all servers in a consistent state. |
| Orchestration | Coordinates multi-tier workflows across servers. |
| Agentless | Needs no agent on managed nodes. It uses SSH for Linux and WinRM for Windows. Linux nodes normally need Python. |
| Version control | Playbooks are text files that can be tracked in Git and shared with a team. |

## 2. Playbook Structure

Playbooks end in `.yml` or `.yaml` and conventionally begin with `---`. A playbook contains one or more **plays**, and each play starts with a hyphen (`-`).

### 2.1 Play Keywords

| Keyword | Required | Description |
|---|---|---|
| `name` | No (recommended) | Human-readable description of the play. |
| `hosts` | Yes | Target hosts or groups from the inventory. |
| `become` | No | Runs tasks with elevated privileges when `true`. |
| `become_method` | No | Escalation method. The default is `sudo`. |
| `gather_facts` | No | Collects host information. The default is `true`. |
| `vars` | No | Variables used within the play. |
| `tasks` | No | List of actions to run. |
| `handlers` | No | Tasks that run only when notified by a changed task. |

### 2.2 Task Components

Each task starts with a hyphen and contains:

- `name`: a descriptive label.
- A module, such as `shell`, `apt`, `dnf`, `copy` or `service`.
- Module parameters, given as key-value pairs.

## 3. Lab Setup

Create a working directory:

```bash
mkdir -p ~/ansible-lab/files && cd ~/ansible-lab
cp /etc/hosts ./hosts
echo '<h1>Deployed by Ansible</h1>' > files/index.html
```

Create the inventory file. Replace the IP addresses and user name with your own.

```bash
cat > inventory.ini << 'EOF'
[webservers]
web1 ansible_host=192.168.1.11

[db]
db1 ansible_host=192.168.1.12

[all:vars]
ansible_user=admin
EOF
```

Verify connectivity:

```bash
ansible all -i inventory.ini -m ping
```

Expected output for each host includes:

```text
web1 | SUCCESS => {
    "changed": false,
    "ping": "pong"
}
```

## 4. Example Playbooks

### 4.1 Run a Command and Display Its Output

```bash
cat > demo1.yml << 'EOF'
---
- name: Demo1
  hosts: all

  tasks:
    - name: Run a command
      ansible.builtin.shell: hostname
      register: hostname_out

    - name: Display output of command
      ansible.builtin.debug:
        msg: "{{ hostname_out.stdout_lines }}"
EOF

ansible-playbook -i inventory.ini demo1.yml
```

Expected output (excerpt, host names will differ):

```text
TASK [Display output of command] ***
ok: [web1] => {
    "msg": [
        "web1"
    ]
}
```

### 4.2 Copy a File and Add a User

```bash
cat > demo2.yml << 'EOF'
---
- name: Demo2
  hosts: db

  tasks:
    - name: Copy hosts file with permissions
      ansible.builtin.copy:
        src: ./hosts
        dest: /tmp/hosts_backup
        mode: '0644'

    - name: Add the user bob
      ansible.builtin.user:
        name: bob
      become: true
      become_method: sudo
EOF

ansible-playbook -i inventory.ini demo2.yml -K
```

`-K` prompts for the sudo password. Omit it if passwordless sudo is configured.

Expected result on the first run:

```text
PLAY RECAP ***
db1  : ok=3  changed=2  unreachable=0  failed=0
```

### 4.3 Configure a Web Server

This playbook targets Debian or Ubuntu hosts, because it uses the `apt` module.

```bash
cat > webserver.yml << 'EOF'
---
- name: Configure Web Server
  hosts: webservers
  become: true
  gather_facts: true

  tasks:
    - name: Install Apache web server
      ansible.builtin.apt:
        name: apache2
        state: present
        update_cache: true

    - name: Ensure Apache is running and enabled
      ansible.builtin.service:
        name: apache2
        state: started
        enabled: true

    - name: Copy custom index.html
      ansible.builtin.copy:
        src: files/index.html
        dest: /var/www/html/index.html
        mode: '0644'
      notify: restart apache

  handlers:
    - name: restart apache
      ansible.builtin.service:
        name: apache2
        state: restarted
EOF

ansible-playbook -i inventory.ini webserver.yml -K
curl http://192.168.1.11
```

Expected output of `curl`:

```text
<h1>Deployed by Ansible</h1>
```

The handler runs only when the copy task reports a change.

## 5. Running Playbooks

| Command | Purpose |
|---|---|
| `ansible-playbook -i inventory.ini demo1.yml --syntax-check` | Checks the playbook syntax. |
| `ansible-playbook -i inventory.ini demo1.yml` | Runs the playbook. |
| `ansible-playbook -i inventory.ini demo1.yml -v` | Verbose output. |
| `ansible-playbook -i inventory.ini demo1.yml -vv` | More verbose output. |

## 6. Ansible Vault

Ansible Vault encrypts sensitive data, such as passwords and API keys, to protect it at rest. It can encrypt whole files or individual variable values.

- **Encrypted variables** are decrypted only when needed.
- **Encrypted files** can protect any content, including tasks and variables. They are decrypted when referenced.

A vault password is required to encrypt, decrypt, view or edit the content.

### 6.1 File Operations

| Command | Purpose |
|---|---|
| `ansible-vault create secrets.yml` | Creates a new encrypted file. |
| `ansible-vault encrypt secrets.yml` | Encrypts an existing file. |
| `ansible-vault view secrets.yml` | Displays the decrypted content. |
| `ansible-vault edit secrets.yml` | Edits the encrypted file. |
| `ansible-vault rekey secrets.yml` | Changes the vault password. |
| `ansible-vault decrypt secrets.yml` | Decrypts the file permanently. |

### 6.2 Encrypt a Single Variable

```bash
ansible-vault encrypt_string --stdin-name db_password
```

Enter the vault password, type the secret, then press `Ctrl+D` twice. Paste the resulting `db_password: !vault |` block under `vars:` in the playbook.

### 6.3 Use an Encrypted File in a Playbook

```bash
echo 'db_password: ExamplePass123' > secrets.yml
ansible-vault encrypt secrets.yml

cat > vault-demo.yml << 'EOF'
---
- name: Vault demo
  hosts: db
  gather_facts: false
  vars_files:
    - secrets.yml

  tasks:
    - name: Confirm that the secret is loaded
      ansible.builtin.debug:
        msg: "Password length is {{ db_password | length }}"
EOF

ansible-playbook -i inventory.ini vault-demo.yml --ask-vault-pass
```

Expected output (excerpt):

```text
ok: [db1] => {
    "msg": "Password length is 14"
}
```

### 6.4 Use a Password File

```bash
read -rsp 'Vault password: ' VP && (umask 077; printf '%s\n' "$VP" > ~/.vault_pass); unset VP
ansible-playbook -i inventory.ini vault-demo.yml --vault-password-file ~/.vault_pass
```

Do not commit the password file to Git. Add `no_log: true` to tasks that handle real secrets, so their values do not appear in output.
