![Ansible: Playbooks, Roles and Vault](images/00-title.svg)
 
# Ansible: Playbooks, Roles and Vault
 
Official documentation based on the *Ansible Notes* slide deck.
 
## Contents
 
1. [Overview](#1-overview)
2. [Architecture](#2-architecture)
3. [Installation](#3-installation)
4. [Inventory](#4-inventory)
5. [Playbooks](#5-playbooks)
6. [Variables and facts](#6-variables-and-facts)
7. [Roles and Galaxy](#7-roles-and-galaxy)
8. [Ansible Vault](#8-ansible-vault)
9. [Templating](#9-templating)
10. [Hands-on lab](#10-hands-on-lab)
11. [Ad-hoc commands and host patterns](#11-ad-hoc-commands-and-host-patterns)
12. [Configuration](#12-configuration)
13. [Testing and CI/CD](#13-testing-and-cicd)
14. [Best practices](#14-best-practices)
15. [Troubleshooting](#15-troubleshooting)
 
## 1. Overview
 
Ansible is an open-source IT automation tool for provisioning, configuration management and application deployment.
 
| Property | Meaning |
|---|---|
| Agentless | Nothing from Ansible is installed as a daemon on managed nodes |
| Declarative | You describe the desired state |
| Idempotent | Well-written tasks change only what needs changing |
| YAML based | Playbooks are readable text files |
 
| Tool | Agent | Language | Model |
|---|---|---|---|
| Ansible | Not required | YAML | Push |
| Puppet | Usual | Puppet DSL | Pull |
| Chef | Usual | Ruby DSL | Pull |
| Salt | Optional | YAML / Python | Push and pull |
 
### Key terms
 
| Term | Definition |
|---|---|
| Control node | Machine that has Ansible installed and runs playbooks |
| Managed node | Host being configured |
| Inventory | Static or dynamic list of managed nodes |
| Module | Unit of code that does the work (`apt`, `copy`, `service`) |
| Task | One call to a module |
| Play | Mapping of a host group to tasks |
| Playbook | YAML file with one or more plays |
| Handler | Task that runs only when notified by a changed task |
| Variable | Value that customises behaviour |
| Fact | System information gathered from a node (`ansible_*`) |
| Role | Reusable directory of tasks, handlers, templates and variables |
| Vault | Encryption for sensitive data |
 
## 2. Architecture
 
![Agentless architecture](images/01-architecture.svg)
 
Linux nodes need SSH access and Python. Windows nodes use WinRM and PowerShell. Privilege escalation (`become`) is needed only for tasks that require it.
 
![Execution flow](images/02-execution-flow.svg)
 
## 3. Installation
 
```bash
# Ubuntu / Debian
sudo apt update
sudo apt install -y software-properties-common
sudo add-apt-repository --yes --update ppa:ansible/ansible   # Ubuntu only
sudo apt install -y ansible
 
# RHEL family
sudo dnf install -y ansible-core      # full "ansible" package needs EPEL
 
# macOS
brew install ansible
 
# Any Linux/macOS, in a virtual environment
python3 -m venv ansible-env && source ansible-env/bin/activate
pip install ansible ansible-lint
 
# Windows: use WSL2 (PowerShell as Administrator), then install inside Ubuntu
wsl --install -d Ubuntu
 
ansible --version
```
 
## 4. Inventory
 
INI format, `inventory/hosts.ini`:
 
```ini
[webservers]
web01 ansible_host=10.0.0.1 ansible_user=ubuntu
web02 ansible_host=10.0.0.2 ansible_user=ubuntu
 
[dbservers]
db01 ansible_host=10.0.1.1 ansible_user=postgres
db02 ansible_host=10.0.1.2 ansible_user=postgres
 
[loadbalancers]
lb01 ansible_host=10.0.2.1
 
[production:children]
webservers
dbservers
loadbalancers
 
[production:vars]
ansible_become=true
ansible_become_method=sudo
env=production
```
 
The same structure in YAML:
 
```yaml
all:
  children:
    production:
      vars:
        ansible_become: true
        env: production
      children:
        webservers:
          hosts:
            web01: {ansible_host: 10.0.0.1, ansible_user: ubuntu}
            web02: {ansible_host: 10.0.0.2, ansible_user: ubuntu}
        dbservers:
          hosts:
            db01: {ansible_host: 10.0.1.1, ansible_user: postgres}
            db02: {ansible_host: 10.0.1.2, ansible_user: postgres}
        loadbalancers:
          hosts:
            lb01: {ansible_host: 10.0.2.1}
```
 
Child groups inherit parent group variables, and the child value wins. Put group data in `group_vars/<group>.yml` and host data in `host_vars/<host>.yml`.
 
```bash
ansible-inventory -i inventory/hosts.ini --graph
```
 
## 5. Playbooks
 
```yaml
---
- name: Deploy web application
  hosts: webservers
  become: true
  vars:
    app_version: "2.1.0"
    nginx_port: 80
 
  pre_tasks:                      # run before roles
    - name: Check disk space
      ansible.builtin.command: df -h
      changed_when: false
 
  roles:
    - nginx
    - app-deploy
 
  tasks:                          # run after roles
    - name: Verify application health
      ansible.builtin.uri:
        url: "http://localhost:{{ nginx_port }}/health"
        status_code: 200
      register: health_check
 
  handlers:
    - name: Restart nginx
      ansible.builtin.service:
        name: nginx
        state: restarted
```
 
### Task patterns
 
```yaml
- name: Install on Debian family only
  ansible.builtin.apt:
    name: nginx
    state: present
  when: ansible_facts['os_family'] == "Debian"
 
- name: Install several packages
  ansible.builtin.package:
    name: "{{ item }}"
    state: present
  loop: [nginx, git, curl]
 
- name: Create application users
  ansible.builtin.user:
    name: "{{ item.name }}"
    shell: "{{ item.shell }}"
    groups: "{{ item.groups }}"
    append: true
  loop:
    - {name: appuser,  shell: /bin/bash, groups: sudo}
    - {name: deployer, shell: /bin/sh,   groups: docker}
 
- name: Get disk usage
  ansible.builtin.command: df -h
  register: disk_usage
  changed_when: false
 
- name: Show result
  ansible.builtin.debug:
    var: disk_usage.stdout_lines
 
- name: Update nginx configuration
  ansible.builtin.template:
    src: nginx.conf.j2
    dest: /etc/nginx/nginx.conf
  notify: Restart nginx
 
- name: Probe an endpoint that may be down
  ansible.builtin.uri:
    url: http://app:8080/health
  ignore_errors: true             # use sparingly
  register: health
```
 
A handler runs once at the end of the play, even when several tasks notify it. It does not run if no notifying task reports `changed`.
 
## 6. Variables and facts
 
![Variable precedence](images/03-variable-precedence.svg)
 
Ansible defines 22 precedence levels, from lowest to highest:
 
| # | Source | # | Source |
|---|---|---|---|
| 1 | Command line values such as `-u` | 12 | Play `vars` |
| 2 | Role defaults | 13 | Play `vars_prompt` |
| 3 | Inventory file or script group vars | 14 | Play `vars_files` |
| 4 | Inventory `group_vars/all` | 15 | Role `vars` |
| 5 | Playbook `group_vars/all` | 16 | Block vars |
| 6 | Inventory `group_vars/*` | 17 | Task vars |
| 7 | Playbook `group_vars/*` | 18 | `include_vars` |
| 8 | Inventory file or script host vars | 19 | `set_fact` and registered vars |
| 9 | Inventory `host_vars/*` | 20 | Role and `include_role` params |
| 10 | Playbook `host_vars/*` | 21 | Include params |
| 11 | Host facts and cached facts | 22 | Extra vars (`-e`) |
 
Common facts:
 
| Fact | Content |
|---|---|
| `ansible_facts['os_family']` | `Debian`, `RedHat` |
| `ansible_facts['distribution_version']` | OS version |
| `ansible_facts['architecture']` | `x86_64` |
| `ansible_facts['default_ipv4']['address']` | Primary IP |
| `ansible_facts['processor_cores']` | Cores per socket |
| `ansible_facts['memtotal_mb']` | Total RAM in MB |
 
```bash
ansible web01 -m ansible.builtin.setup -a 'filter=ansible_distribution*'
```
 
## 7. Roles and Galaxy
 
![Roles and handlers](images/04-roles-handlers.svg)
 
```text
roles/nginx/
├── tasks/main.yml        # entry point
├── handlers/main.yml     # reload / restart
├── templates/            # Jinja2 files
├── files/                # static files
├── defaults/main.yml     # lowest-priority variables
├── vars/main.yml         # high-priority role variables
└── meta/main.yml         # metadata and dependencies
```
 
`requirements.yml` declares dependencies. Pin versions that you have tested.
 
```yaml
---
roles:
  - name: geerlingguy.nginx
    version: 3.2.0
  - name: geerlingguy.mysql
    version: 4.1.0
collections:
  - name: community.general
  - name: community.docker
```
 
```bash
ansible-galaxy role init roles/myrole
ansible-galaxy role install -r requirements.yml
ansible-galaxy collection install -r requirements.yml
```
 
## 8. Ansible Vault
 
![Vault workflow](images/05-vault.svg)
 
| Command | Purpose |
|---|---|
| `ansible-vault create secrets.yml` | Create a new encrypted file |
| `ansible-vault encrypt secrets.yml` | Encrypt an existing file |
| `ansible-vault view secrets.yml` | Read without decrypting on disk |
| `ansible-vault edit secrets.yml` | Edit in place |
| `ansible-vault rekey secrets.yml` | Change the password |
| `ansible-vault decrypt secrets.yml` | Restore plain text |
| `ansible-vault encrypt_string --stdin-name db_pass` | Encrypt a single value (type it, then Ctrl-D twice) |
 
Supply the password at run time:
 
```bash
ansible-playbook deploy.yml --ask-vault-pass
ansible-playbook deploy.yml --vault-password-file ~/.vault_pass
ANSIBLE_VAULT_PASSWORD_FILE=~/.vault_pass ansible-playbook deploy.yml
```
 
Using a vaulted file in a play:
 
```yaml
---
- name: Configure database user
  hosts: dbservers
  become: true
  vars_files:
    - secrets.yml                 # vault-encrypted, defines vault_db_password
  tasks:
    - name: Create application user
      community.mysql.mysql_user:
        name: app
        password: "{{ vault_db_password }}"
        login_unix_socket: /run/mysqld/mysqld.sock
      no_log: true
```
 
Rules: prefix secret variables with `vault_`, never commit the password file, and set `no_log: true` or `diff: false` on tasks that handle secrets.
 
## 9. Templating
 
Ansible renders configuration files with Jinja2.
 
| Syntax | Purpose |
|---|---|
| `{{ var }}` | Substitute a value |
| `{{ var \| default('x') }}` | Fallback value |
| `{{ var \| upper }}` | String filter |
| `{% if condition %} ... {% endif %}` | Conditional block |
| `{% for item in list %} ... {% endfor %}` | Loop block |
 
```jinja
worker_processes {{ nginx_worker_processes | default('auto') }};
events { worker_connections {{ nginx_worker_connections | default(1024) }}; }
http {
    server {
        listen {{ nginx_port | default(80) }};
        server_name {{ inventory_hostname }};
        location / {
{% for header in nginx_headers | default([]) %}
            add_header {{ header.name }} "{{ header.value }}";
{% endfor %}
            proxy_pass http://{{ app_host }}:{{ app_port }};
        }
    }
}
```
 
## 10. Hands-on lab
 
This lab runs entirely on the local machine, needs no root access and covers a role, a template, a handler and Vault. The script is also in [`scripts/ansible-lab.sh`](scripts/ansible-lab.sh).
 
```bash
#!/usr/bin/env bash
set -euo pipefail
mkdir -p ansible-lab && cd ansible-lab
mkdir -p roles/web/{tasks,handlers,templates,defaults} group_vars/all
 
cat > ansible.cfg <<'CFG'
[defaults]
inventory = ./inventory.ini
callback_result_format = yaml
CFG
 
cat > inventory.ini <<'INV'
[webservers]
localhost ansible_connection=local
INV
 
cat > site.yml <<'YML'
---
- name: Deploy demo web config
  hosts: webservers
  roles:
    - web
YML
 
cat > roles/web/defaults/main.yml <<'YML'
---
app_dir: /tmp/ansible-demo
http_port: 8080
YML
 
cat > roles/web/tasks/main.yml <<'YML'
---
- name: Create application directory
  ansible.builtin.file:
    path: "{{ app_dir }}"
    state: directory
    mode: "0755"
 
- name: Render configuration
  ansible.builtin.template:
    src: app.conf.j2
    dest: "{{ app_dir }}/app.conf"
    mode: "0600"
  diff: false
  notify: Report change
YML
 
cat > roles/web/handlers/main.yml <<'YML'
---
- name: Report change
  ansible.builtin.debug:
    msg: "Configuration changed; a real service would reload here"
YML
 
cat > roles/web/templates/app.conf.j2 <<'J2'
host={{ inventory_hostname }}
port={{ http_port }}
db_password={{ db_password }}
J2
 
printf -- '---\ndb_password: "{{ vault_db_password }}"\n' > group_vars/all/vars.yml
printf -- '---\nvault_db_password: "ChangeMe123"\n' > group_vars/all/vault.yml
( umask 077; echo 'labpass' > .vault_pass )      # demo password only
echo '.vault_pass' > .gitignore
 
export ANSIBLE_VAULT_PASSWORD_FILE="$PWD/.vault_pass"
ansible-vault encrypt group_vars/all/vault.yml
head -1 group_vars/all/vault.yml
ansible all -m ansible.builtin.ping
ansible-playbook site.yml --syntax-check
ansible-playbook site.yml        # first run: changes
ansible-playbook site.yml        # second run: no changes
cat /tmp/ansible-demo/app.conf
```
 
Run it in a directory that has no existing `ansible-lab` folder:
 
```bash
rm -rf /tmp/ansible-demo
bash scripts/ansible-lab.sh
```
 
Expected output (trimmed):
 
```text
$ANSIBLE_VAULT;1.1;AES256
localhost | SUCCESS => ... ping: pong
playbook: site.yml
 
# first run
localhost                  : ok=4    changed=2    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0
# second run (idempotent)
localhost                  : ok=3    changed=0    unreachable=0    failed=0    skipped=0    rescued=0    ignored=0
 
host=localhost
port=8080
db_password=ChangeMe123
```
 
## 11. Ad-hoc commands and host patterns
 
Use ad-hoc commands for one-off tasks. Anything repeated belongs in a playbook.
 
```bash
ansible all -m ansible.builtin.ping
ansible webservers -m ansible.builtin.apt -a 'name=nginx state=present' -b
ansible web01 -m ansible.builtin.shell -a 'uptime'
ansible all -m ansible.builtin.copy -a 'src=./motd dest=/etc/motd' -b --check --diff
```
 
| Flag | Meaning |
|---|---|
| `-i` | Inventory |
| `-b` / `-K` | Become / ask become password |
| `-u` / `-k` | Remote user / ask SSH password |
| `-f N` | Forks |
| `-v`, `-vvv` | Verbosity |
 
| Pattern | Targets |
|---|---|
| `all` | Every host |
| `webservers:dbservers` | Union |
| `webservers:&production` | Intersection |
| `webservers:!web01` | Exclusion |
| `webservers[0]` | First host |
| `10.0.0.*` | Wildcard on host names or addresses |
 
Common modules: `apt`, `dnf`, `copy`, `template`, `file`, `command`, `shell`, `service`, `user`, `group`, `ping`, `git`, `pip`, `uri`, `cron`, `ansible.posix.firewalld`, `community.docker.docker_container`.
 
## 12. Configuration
 
The first file found is used: `ANSIBLE_CONFIG`, `./ansible.cfg`, `~/.ansible.cfg`, `/etc/ansible/ansible.cfg`.
 
```ini
[defaults]
inventory = ./inventory
remote_user = deploy
forks = 20
timeout = 30
host_key_checking = True
retry_files_enabled = False
callback_result_format = yaml
 
[privilege_escalation]
become = False
become_method = sudo
become_user = root
 
[ssh_connection]
pipelining = True
ssh_args = -C -o ControlMaster=auto -o ControlPersist=60s
```
 
Keep host key checking on in production. Pipelining reduces SSH operations but requires that `requiretty` is not set in sudoers.
 
## 13. Testing and CI/CD
 
| Tool | Use | Command |
|---|---|---|
| ansible-lint | Static analysis | `ansible-lint site.yml` |
| Check mode | Dry run with differences | `ansible-playbook site.yml --check --diff` |
| Molecule | Role tests in containers or VMs | `molecule test` |
| ansible-test | Collection sanity, unit and integration tests | `ansible-test sanity` |
 
Check mode is a prediction: `command` and `shell` tasks are normally skipped.
 
![CI/CD pipeline](images/06-cicd.svg)
 
`.github/workflows/deploy.yml` (the runner must be able to reach your hosts):
 
```yaml
name: Deploy with Ansible
on:
  push:
    branches: [main]
jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Install Ansible
        run: pip install ansible ansible-lint
      - name: Lint
        run: ansible-lint site.yml
      - name: Prepare credentials
        env:
          VAULT_PASSWORD: ${{ secrets.VAULT_PASSWORD }}
          SSH_PRIVATE_KEY: ${{ secrets.SSH_PRIVATE_KEY }}
          KNOWN_HOSTS: ${{ secrets.KNOWN_HOSTS }}
        run: |
          umask 077
          mkdir -p ~/.ssh
          printf '%s\n' "$VAULT_PASSWORD" > ~/.vault_pass
          printf '%s\n' "$SSH_PRIVATE_KEY" > ~/.ssh/id_ed25519
          printf '%s\n' "$KNOWN_HOSTS" > ~/.ssh/known_hosts
      - name: Dry run
        run: ansible-playbook site.yml --check --vault-password-file ~/.vault_pass
      - name: Deploy
        run: ansible-playbook site.yml --vault-password-file ~/.vault_pass
```
 
## 14. Best practices
 
- Use roles to separate concerns instead of one long playbook.
- Give every task a clear, action-oriented name.
- Prefer modules over `shell`; if you must use `shell`, add `creates`, `removes` or `changed_when`.
- Set `become` only where it is required.
- Encrypt all secrets with Vault.
- Lint and dry-run before production changes.
 
## 15. Troubleshooting
 
| Symptom | Likely cause | Fix |
|---|---|---|
| `UNREACHABLE` | SSH down, wrong IP, user or key, firewall | `ssh user@host`; `nc -zv host 22`; run with `-vvv` |
| `Missing sudo password` | sudo requires a password | Run with `--ask-become-pass` or vault `ansible_become_password` |
| `couldn't resolve module/action` | Typo or missing collection | `ansible-galaxy collection install <name>`; use the full module name |
| `is undefined` | Variable missing, misspelled or out of scope | Inspect with `debug`; add a `default()` filter |
| Task is `changed` on every run | `command` or `shell` without a guard | Use a module, `creates` or `changed_when` |
 
Useful flags: `--syntax-check`, `--check --diff`, `--step`, `--list-hosts`, `--list-tasks`, `-vvv`.
 
## References
 
- <https://docs.ansible.com>
- <https://galaxy.ansible.com>
 
