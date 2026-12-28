# W1M2 - VM의 MySQL을 호스트의 Jupyter Notebook에서 다루기

내 PC 안에 VM으로 Ubuntu 서버를 만들고, 그 서버의 MySQL을 호스트의 Jupyter Notebook(PyMySQL)에서 원격으로 다룬다.

```
+----------- Host PC -----------+        +------ VM (Ubuntu Server) ------+
|  Jupyter Notebook             |  TCP   |  MySQL Server 8.4 LTS          |
|  `- PyMySQL ------------------+--3306--+-> softeer DB                   |
+-------------------------------+        +--------------------------------+
     192.168.64.1 (bridge100)                   192.168.64.2 (enp0s1)
```

## 제출 파일

| 파일 | 내용 |
|---|---|
| `W1M2.ipynb` | 테이블 생성, CRUD, 트랜잭션을 모두 실행한 노트북 |
| `README.md` | 이 문서 |
| `.env.example` | 실제 비밀번호를 뺀 접속 정보 예시 |

## 작업 방식: AI 도움을 받은 범위와 내가 한 일

이 미션은 AI 코딩 도구(Claude Code)의 도움을 받아 진행했다. 어디까지가 AI가 한 일이고 어디부터가 내가 한 일인지 구분해서 적는다.

### AI의 도움을 받은 부분

- **VM 준비**: UTM 설치, Ubuntu 이미지 다운로드와 체크섬 확인, UTM에서 VM 생성(사양, 네트워크 설정)과 첫 부팅을 AI가 했다. 처음에는 VM 생성도 직접 할 계획이었지만 AI에게 맡겼다.
- **설치 중 막힌 곳**: 화면이 나오지 않던 문제(디스플레이 장치)와 재부팅 후 설치 화면이 다시 뜬 문제(ISO 분리)는 AI가 원인을 찾고 고쳤다. 설치 화면의 각 단계에서 무엇을 골라야 하는지도 AI에게 물어보며 진행했다.
- **MySQL 설치와 설정**: `apt` 설치, `mysql_secure_installation`, `softeer` DB와 사용자 생성, `bind-address` 변경, 접속 확인은 AI가 ssh로 VM에 접속해서 실행했다. 아래 3장의 명령어 목록은 그때 실제로 실행된 명령이다.
- **노트북과 README 초안**: `W1M2.ipynb`의 코드와 설명, 이 README의 초안은 AI가 작성했다.

### 내가 한 부분

- **결정**
  - 게스트 OS를 Ubuntu 26.04 LTS로 정했다. (AI는 자료가 많은 24.04를 먼저 골랐다.)
  - 네트워크를 Shared Network(NAT) 하나로, 포트포워딩 없이 쓰기로 정했다. 기준은 2장에 적었다.
  - 회원 삭제 방법을 soft delete로 바꿨다. AI의 초안은 "주문을 먼저 삭제"였는데, 물리 삭제는 복구가 어렵다고 판단해서 바꾸도록 했다.
- **Ubuntu 설치**: 설치 화면(프록시, 프로필, OpenSSH 서버 체크, snap 선택 등)은 직접 진행했다.
- **ssh 설정**: 호스트 터미널에서 `ssh-copy-id`로 키를 등록하고 sudo 설정을 직접 실행했다.
- **VM에서 직접 확인**: VM에 로그인해서 `sudo mysql`로 들어가 DB와 테이블이 실제로 만들어져 있는지 확인했다. (3장의 스크린샷)
- **노트북 실행**: JupyterLab에서 셀을 직접 실행하며 결과를 확인했다. 제출한 노트북의 출력은 내가 실행한 결과다.

### 솔직한 한계

VM 생성과 MySQL 설치·설정 명령은 내가 직접 입력한 것이 아니라, AI가 실행한 것을 결과로 확인한 것이다. 과제가 말하는 "VM을 직접 설치하는 과정" 중 내가 직접 한 것은 Ubuntu 설치 화면 진행과 그 이후의 확인이다.

## 1. VM 환경

| 항목 | 값 |
|---|---|
| 호스트 | macOS (Apple Silicon) |
| 가상화 도구 | UTM 5.0.9 (QEMU, 하이퍼바이저 가속) |
| 게스트 OS | Ubuntu Server 26.04.1 LTS (ARM64), GUI 없음 |
| VM 사양 | vCPU 2, 메모리 4GB, 디스크 20GB |
| 네트워크 | UTM Shared Network (NAT) 하나, 포트포워딩 없음 |
| VM IP | 192.168.64.2 |

설치 중에 OpenSSH 서버를 함께 설치했고, 호스트 터미널에서 `ssh softeer@192.168.64.2`로 접속한다.

### OS 버전: `cat /etc/os-release`

```
PRETTY_NAME="Ubuntu 26.04.1 LTS"
NAME="Ubuntu"
VERSION_ID="26.04"
VERSION="26.04.1 LTS (Resolute Raccoon)"
VERSION_CODENAME=resolute
ID=ubuntu
ID_LIKE=debian
```

### CPU와 메모리: `nproc`, `free -h`

```
$ nproc
2

$ free -h
               total        used        free      shared  buff/cache   available
Mem:           3.3Gi       387Mi       2.5Gi       5.1Mi       590Mi       2.9Gi
Swap:             0B          0B          0B
```

VM에 4GB를 줬지만 커널과 펌웨어가 쓰는 몫을 뺀 3.3Gi가 total로 보인다.

### 디스크: `df -h`

```
Filesystem                         Size  Used Avail Use% Mounted on
tmpfs                              677M  1.3M  675M   1% /run
/dev/mapper/ubuntu--vg-ubuntu--lv  9.8G  3.8G  5.6G  41% /
tmpfs                              1.7G     0  1.7G   0% /dev/shm
tmpfs                              1.7G     0  1.7G   0% /tmp
/dev/vda2                          1.7G  230M  1.4G  15% /boot
/dev/vda1                          952M  6.6M  945M   1% /boot/efi
tmpfs                              339M  8.0K  339M   1% /run/user/1000
```

(`efivarfs`와 `/run/credentials/*` 줄은 생략했다.)

디스크는 20GB인데 `/`가 9.8G인 이유: Ubuntu 설치 프로그램의 기본 LVM 구성은 볼륨 그룹의 절반 정도만 루트 볼륨에 할당하고 나머지는 비워 둔다. 모자라면 `lvextend`로 늘릴 수 있다.

### IP 주소: `ip addr`

```
1: lo: <LOOPBACK,UP,LOWER_UP> mtu 65536 qdisc noqueue state UNKNOWN group default qlen 1000
    inet 127.0.0.1/8 scope host lo
2: enp0s1: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500 qdisc pfifo_fast state UP group default qlen 1000
    link/ether de:9d:e4:3a:e4:d9 brd ff:ff:ff:ff:ff:ff
    inet 192.168.64.2/24 metric 100 brd 192.168.64.255 scope global dynamic enp0s1
```

(IPv6 줄은 생략했다.)

## 2. 네트워크 구성과 선택 기준

UTM의 **Shared Network** 하나만 쓴다. 포트포워딩은 설정하지 않았다. VM은 `192.168.64.0/24` 가상 서브넷에서 DHCP로 주소를 받고, 호스트는 같은 서브넷의 `192.168.64.1`(bridge100)을 갖는다.

### 선택 기준

네트워크 모드를 고를 때 세 가지를 기준으로 삼았다.

1. VM에서 인터넷이 되어야 한다. `apt`로 MySQL을 설치해야 하기 때문이다.
2. 호스트에서 VM의 SSH(22)와 MySQL(3306)에 접속할 수 있어야 한다. 가능하면 포트포워딩 규칙 없이.
3. 실습용 DB가 내 PC 밖의 다른 기기에 노출되지 않아야 한다.

| 모드 | 1. VM 인터넷 | 2. 호스트 → VM 접속 | 3. 외부 비노출 | 판단 |
|---|---|---|---|---|
| Shared Network (NAT) | 됨 | 됨 (VM IP로 바로) | 됨 | 선택 |
| 브리지 | 됨 | 됨 | 안 됨 (공유기에서 IP를 받아 같은 네트워크의 다른 기기에도 보임) | 제외 |
| Host-only | 안 됨 (`apt` 설치 불가) | 됨 | 됨 | 제외 |

- Host-only는 `apt` 설치가 안 되므로 쓰지 않고 NAT로 정했다.
- VirtualBox의 NAT는 호스트에서 VM으로 접속하려면 포트포워딩이 필요하다. UTM의 Shared Network는 NAT 방식이면서도 호스트와 VM이 같은 가상 서브넷에 놓여서, 포트포워딩 없이 호스트에서 VM IP로 바로 접속된다. 이 차이는 AI의 설명으로 알았고, 실제로 `ssh softeer@192.168.64.2`와 `mysql -h 192.168.64.2`가 포트포워딩 없이 접속되는 것으로 확인했다.
- 한계: VM IP는 DHCP로 받은 주소라 바뀔 수 있다. 바뀌면 `.env`의 `DB_HOST`를 고쳐야 한다.

## 3. MySQL 설치와 설정

### 버전: `mysql --version`

```
mysql  Ver 8.4.13-0ubuntu0.26.04.1 for Linux on aarch64 ((Ubuntu))
```

### 사용한 명령어

**설치와 서비스 확인**

```bash
sudo apt-get update
sudo apt-get install -y mysql-server
systemctl status mysql        # Active: active (running), Status: "Server is operational"
systemctl is-enabled mysql    # enabled
```

**기본 보안 설정**

```bash
sudo mysql_secure_installation
```

| 질문 | 답 |
|---|---|
| VALIDATE PASSWORD 컴포넌트 설정 | y, 정책 1 (MEDIUM: 8자 이상, 숫자·대소문자·특수문자) |
| root 비밀번호 | 건너뜀 (Ubuntu의 root는 `auth_socket` 인증이라 자동으로 생략된다) |
| 익명 사용자 제거 | y |
| root 원격 로그인 금지 | y |
| test DB 제거 | y |
| 권한 테이블 다시 읽기 | y |

**DB와 사용자 생성** (`sudo mysql`로 접속해서 실행)

```sql
CREATE DATABASE IF NOT EXISTS softeer CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER IF NOT EXISTS 'softeer_user'@'192.168.64.%' IDENTIFIED BY '<비밀번호>';
GRANT ALL PRIVILEGES ON softeer.* TO 'softeer_user'@'192.168.64.%';
FLUSH PRIVILEGES;
```

- 권한은 `softeer.*`에만 준다. `SHOW GRANTS` 결과는 아래 두 줄뿐이고, `USAGE ON *.*`는 "접속만 가능, 전역 권한 없음"이라는 뜻이다.
  ```
  GRANT USAGE ON *.* TO `softeer_user`@`192.168.64.%`
  GRANT ALL PRIVILEGES ON `softeer`.* TO `softeer_user`@`192.168.64.%`
  ```
- 접속 허용 호스트를 `%`가 아니라 `192.168.64.%`로 제한했다. Shared Network 서브넷에서 오는 접속만 받는다.
- root는 `root@localhost` 하나뿐이고 `auth_socket` 인증이라, VM 안에서 `sudo mysql`로만 들어갈 수 있다.
  ```
  user              host           plugin
  root              localhost      auth_socket
  softeer_user      192.168.64.%   caching_sha2_password
  ```

**VM 안에서 직접 확인**

VM에 로그인해서 `sudo mysql`로 들어가 `softeer` DB와 노트북이 만든 `member`, `orders` 테이블을 확인했다.

![VM에서 sudo mysql로 DB와 테이블을 확인한 화면](images/vm-mysql-show-tables.png)

**bind-address 설정** (`/etc/mysql/mysql.conf.d/mysqld.cnf`)

```bash
sudo sed -i.bak "s/^bind-address\s*=.*/bind-address\t\t= 0.0.0.0/" /etc/mysql/mysql.conf.d/mysqld.cnf
sudo systemctl restart mysql
```

- 기본값 `127.0.0.1`은 VM 내부 접속만 받는다. `0.0.0.0`으로 바꿔 VM의 모든 인터페이스에서 받게 했다.
- VM IP(`192.168.64.2`)를 직접 적지 않은 이유: DHCP로 받은 주소라 바뀔 수 있고, 바뀌면 MySQL이 시작에 실패한다. VM은 NAT 뒤에 있어서 호스트 밖에서는 닿지 않고, 계정도 서브넷으로 제한했다.
- X Protocol용 `mysqlx-bind-address`는 쓰지 않으므로 `127.0.0.1` 그대로 두었다.

**포트 확인**: `sudo ss -tlnp`

```
State  Recv-Q Send-Q Local Address:Port  Peer Address:Port Process
LISTEN 0      70         127.0.0.1:33060      0.0.0.0:*    users:(("mysqld",pid=7060,fd=19))
LISTEN 0      4096         0.0.0.0:22         0.0.0.0:*    users:(("sshd",pid=1024,fd=3),("systemd",pid=1,fd=189))
LISTEN 0      151          0.0.0.0:3306       0.0.0.0:*    users:(("mysqld",pid=7060,fd=21))
```

설정 전에는 `127.0.0.1:3306`이었고, 설정 후 `0.0.0.0:3306`에서 대기한다.

**호스트에서 접속 확인** (mysql 클라이언트)

```
$ mysql -h 192.168.64.2 -P 3306 -u softeer_user -p -e "SELECT VERSION(), CURRENT_USER(); SHOW DATABASES;"
+-------------------------+---------------------------+
| version                 | connected_as              |
+-------------------------+---------------------------+
| 8.4.13-0ubuntu0.26.04.1 | softeer_user@192.168.64.% |
+-------------------------+---------------------------+
+--------------------+
| Database           |
+--------------------+
| information_schema |
| performance_schema |
| softeer            |
+--------------------+
```

root로 원격 접속을 시도하면 거부된다.

```
$ mysql -h 192.168.64.2 -u root
ERROR 1045 (28000): Access denied for user 'root'@'_gateway' (using password: NO)
```

## 4. 노트북 실행 방법

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env          # 실제 접속 정보로 채운다
.venv/bin/jupyter lab W1M2.ipynb
```

- 접속 정보는 `.env`에서 읽는다. `.env`는 `.gitignore`에 들어 있다.
- 노트북은 테이블을 지우고 새로 만드는 것부터 시작하므로, 처음부터 다시 실행해도 같은 결과가 나온다.
- CRUD는 SQL로만 처리하고 값은 모두 `%s`로 바인딩한다. pandas는 결과 출력에만 쓴다.

### 회원 삭제 방법: soft delete

주문이 있는 회원을 `DELETE`하면 외래키 제약(`ON DELETE RESTRICT`) 때문에 오류 1451로 거부된다. 외래키 제약을 지키면서 회원을 삭제하는 방법으로 **탈퇴 일시 컬럼(`member.deleted_at`)을 쓰는 soft delete**를 골랐다. 회원 행을 지우지 않고 `deleted_at`에 탈퇴 일시를 기록하며, 활동 중인 회원은 `deleted_at IS NULL`로 조회한다.

고른 이유

- 물리 삭제는 복구가 어렵다. `DELETE`가 커밋되면 되돌릴 방법은 백업 복원뿐이다. soft delete는 `deleted_at`을 다시 `NULL`로 바꾸면 복구된다.
- 주문 이력이 남는다. 주문을 먼저 지우거나 `ON DELETE CASCADE`를 쓰면 회원과 함께 주문 기록도 사라진다.
- 행을 지우지 않으므로 외래키 제약을 그대로 둘 수 있다. 회원 행을 물리적으로 지우려는 시도는 계속 DB가 막는다.

대가

- 회원을 조회하는 모든 쿼리에 `deleted_at IS NULL` 조건이 필요하다.
- 탈퇴한 회원의 이메일이 UNIQUE 제약에 남아서 같은 이메일로 다시 가입할 수 없다.
- 개인정보를 실제로 지워야 하는 경우에는 별도의 파기 절차가 필요하다.

## 5. 겪었던 문제와 해결 방법

### UTM 화면에 "Display output is not active"만 나옴
- 상황: VM을 시작했는데 설치 화면 대신 이 문구만 보였다.
- 원인: 디스플레이 장치를 `virtio-ramfb`로 설정했다. 이 장치는 부트로더 단계까지만 출력하고, Ubuntu 커널이 올라온 뒤에는 화면이 끊겼다.
- 해결: 디스플레이 장치를 `virtio-gpu-pci`로 바꾸고 다시 시작했다. 부팅 메뉴가 넘어가는 30초 정도는 같은 문구가 보이지만, 커널이 뜨면 화면이 나온다.

### 설치 후 재부팅했더니 설치 화면이 다시 뜸
- 원인: 설치 ISO가 VM에 연결된 채로 재부팅해서 디스크가 아니라 ISO로 다시 부팅됐다.
- 해결: VM을 끄고 ISO 드라이브를 분리한 뒤 다시 켰다. 첫 설치는 이미 디스크에 끝나 있었고, 설치 프로그램은 디스크에 쓰기 전 단계였기 때문에 재설치는 필요 없었다.

### 호스트에서 MySQL 접속 거부 (ERROR 2003)
- 상황: DB와 사용자를 만든 직후 호스트에서 접속했더니 거부됐다.
  ```
  ERROR 2003 (HY000): Can't connect to MySQL server on '192.168.64.2:3306' (61)
  ```
- 원인: `ss -tlnp`로 보니 MySQL이 `127.0.0.1:3306`에서만 대기하고 있었다. 계정이나 비밀번호 문제가 아니라, VM 밖에서 오는 연결을 아예 받지 않는 상태였다.
- 해결: `bind-address`를 `0.0.0.0`으로 바꾸고 MySQL을 재시작했다.

### VM에서 `mysql`만 입력하면 접속 거부 (ERROR 1045)
- 상황: VM에 로그인해서 `mysql`을 실행했더니 거부됐다. (위 스크린샷의 첫 명령)
  ```
  ERROR 1045 (28000): Access denied for user 'softeer'@'localhost' (using password: NO)
  ```
- 원인: `mysql`은 리눅스 로그인 계정 이름(`softeer`)으로 접속을 시도하는데, MySQL에는 `softeer@localhost`라는 계정이 없다. MySQL의 root는 `auth_socket` 인증이라 리눅스의 root 권한으로 실행해야만 들어갈 수 있다.
- 해결: `sudo mysql`로 접속했다.

### `ssh-copy-id`가 "Host key verification failed"로 실패
- 원인: 키보드 입력을 받을 수 없는 비대화형 셸에서 실행해서, 처음 접속하는 호스트의 지문 확인(yes/no)과 비밀번호 입력에 답할 수 없었다.
- 해결: 일반 터미널에서 다시 실행했다.

### Ubuntu 이미지 다운로드가 매우 느림
- 상황: 공식 서버(cdimage.ubuntu.com)에서 3GB 이미지를 받는데 초당 0.2~1MB였다.
- 확인: 다른 서버로는 초당 6MB 이상 나와서 회선이 아니라 공식 서버 쪽이 느린 것이었다. 국내 KAIST 미러는 26.04.1이 아직 없었다.
- 해결: 같은 파일이 있는 다른 미러에서 이어받았고(`curl -C -`), 공식 `SHA256SUMS`의 값과 체크섬이 일치하는지 확인했다.

### Apple Silicon에서는 ARM64 이미지를 받아야 함
- AMD64 이미지를 쓰면 CPU를 에뮬레이션해서 매우 느리다. `ubuntu-26.04.1-live-server-arm64.iso`를 받아 가상화(하이퍼바이저 가속)로 실행했다.

### 참고: DB의 시각이 한국 시각과 9시간 차이남
- VM의 시간대가 UTC라서 `CURRENT_TIMESTAMP`로 들어간 `joined_at`, `ordered_at`이 UTC로 저장된다. 오류는 아니다. 한국 시각으로 저장하려면 VM에서 `sudo timedatectl set-timezone Asia/Seoul` 후 MySQL을 재시작하면 된다.
