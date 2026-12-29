# W1M2 - VM의 MySQL을 호스트의 Jupyter Notebook에서 다루기

내 PC 안에 VM으로 Ubuntu 서버를 만들고, 그 서버의 MySQL을 호스트의 Jupyter Notebook(PyMySQL)에서 원격으로 다룬 기록이다.

```
+----------- Host PC -----------+        +------ VM (Ubuntu Server) ------+
|  Jupyter Notebook             |  TCP   |  MySQL Server 8.4 LTS          |
|  `- PyMySQL ------------------+--3306--+-> softeer DB                   |
+-------------------------------+        +--------------------------------+
     192.168.64.1 (bridge100)                   192.168.64.2 (enp0s1)
```

## 한눈에 보기

| 항목 | 결과 |
|---|---|
| VM | UTM에 Ubuntu Server 26.04.1 LTS (ARM64), vCPU 2 / 메모리 4GB / 디스크 20GB |
| 네트워크 | UTM Shared Network(NAT) 하나, 포트포워딩 없음. 호스트에서 VM IP로 SSH(22)·MySQL(3306) 접속 |
| MySQL | 8.4.13, `softeer` DB와 그 DB에만 권한이 있는 `softeer_user`, root는 원격 접속 불가 |
| 노트북 | `W1M2.ipynb`: 테이블 생성, CRUD, 트랜잭션, 보너스 3개. 코드 셀 24개가 모두 실행된 상태이고 오류 없음 |
| 작업 방식 | 무엇을 어떻게 할지는 내가 정했고, 명령 실행과 코드 작성은 AI(Claude Code)에게 시켰다. 구분은 [6장](#6-작업-방식-결정은-내가-실행은-ai가)에 적었다 |

**제출 파일**

| 파일 | 내용 |
|---|---|
| [`W1M2.ipynb`](W1M2.ipynb) | 모든 셀이 실행된 노트북 |
| `README.md` | 이 문서 |
| [`.env.example`](.env.example) | 실제 비밀번호를 뺀 접속 정보 예시 |

**목차**

1. [VM 환경](#1-vm-환경)
2. [네트워크 구성과 선택 기준](#2-네트워크-구성과-선택-기준)
3. [MySQL 설치와 설정](#3-mysql-설치와-설정)
4. [노트북](#4-노트북)
5. [겪었던 문제와 해결 방법](#5-겪었던-문제와-해결-방법)
6. [작업 방식: 결정은 내가, 실행은 AI가](#6-작업-방식-결정은-내가-실행은-ai가)

## 1. VM 환경

| 항목 | 값 |
|---|---|
| 호스트 | macOS (Apple Silicon) |
| 가상화 도구 | UTM 5.0.9 (QEMU, 하이퍼바이저 가속) |
| 게스트 OS | Ubuntu Server 26.04.1 LTS (ARM64), GUI 없음 |
| VM 사양 | vCPU 2, 메모리 4GB, 디스크 20GB |
| VM IP | 192.168.64.2 |

설치 중에 OpenSSH 서버를 함께 설치했고, 호스트 터미널에서 `ssh softeer@192.168.64.2`로 접속한다. 아래는 ssh로 접속해서 확인한 결과다.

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

디스크는 20GB인데 `/`가 9.8G다. Ubuntu 설치 프로그램의 기본 LVM 구성이 볼륨 그룹(17.3G) 중 10G만 루트 볼륨에 할당하고 나머지는 비워 두기 때문이다. 모자라면 `lvextend`로 늘릴 수 있다.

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

UTM의 **Shared Network** 하나만 쓰고, 포트포워딩은 설정하지 않았다. VM은 `192.168.64.0/24` 가상 서브넷에서 DHCP로 주소를 받고, 호스트는 같은 서브넷의 `192.168.64.1`(bridge100)을 갖는다.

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

세 기준을 모두 만족하는 것은 Shared Network뿐이었다.

### 알아 둘 점

- **포트포워딩이 필요 없는 이유**: VirtualBox의 NAT는 호스트에서 VM으로 접속하려면 포트포워딩이 필요하다. UTM의 Shared Network는 NAT 방식이면서도 호스트와 VM이 같은 가상 서브넷에 놓여서 호스트에서 VM IP로 바로 접속된다. 이 차이는 AI의 설명으로 알았고, `ssh softeer@192.168.64.2`와 `mysql -h 192.168.64.2`가 포트포워딩 없이 접속되는 것으로 확인했다.
- **한계**: VM IP는 DHCP로 받은 주소라 바뀔 수 있다. 바뀌면 `.env`의 `DB_HOST`를 고쳐야 한다.

## 3. MySQL 설치와 설정

### 버전: `mysql --version`

```
mysql  Ver 8.4.13-0ubuntu0.26.04.1 for Linux on aarch64 ((Ubuntu))
```

### 3-1. 설치와 서비스 확인

```bash
sudo apt-get update
sudo apt-get install -y mysql-server
systemctl status mysql        # Active: active (running), Status: "Server is operational"
systemctl is-enabled mysql    # enabled
```

### 3-2. 기본 보안 설정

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

### 3-3. DB와 사용자 생성

`sudo mysql`로 접속해서 실행했다.

```sql
CREATE DATABASE IF NOT EXISTS softeer CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
CREATE USER IF NOT EXISTS 'softeer_user'@'192.168.64.%' IDENTIFIED BY '<비밀번호>';
GRANT ALL PRIVILEGES ON softeer.* TO 'softeer_user'@'192.168.64.%';
FLUSH PRIVILEGES;
```

요구사항을 어떻게 지켰는지

| 요구사항 | 지킨 방법 | 확인 |
|---|---|---|
| 사용자는 `softeer` DB에만 권한을 가진다 | `GRANT ... ON softeer.*`만 실행 | `SHOW GRANTS` 결과가 아래 두 줄뿐이다 |
| root로 원격 접속하면 안 된다 | root는 `root@localhost` 하나뿐이고 `auth_socket` 인증 | 호스트에서 root로 접속하면 거부된다 (3-5) |

```
GRANT USAGE ON *.* TO `softeer_user`@`192.168.64.%`
GRANT ALL PRIVILEGES ON `softeer`.* TO `softeer_user`@`192.168.64.%`
```

- `USAGE ON *.*`는 "접속만 가능, 전역 권한 없음"이라는 뜻이다.
- 접속 허용 호스트도 `%`가 아니라 `192.168.64.%`로 제한했다. Shared Network 서브넷에서 오는 접속만 받는다.

### 3-4. bind-address 설정

`/etc/mysql/mysql.conf.d/mysqld.cnf`의 `bind-address`를 바꾸고 MySQL을 재시작했다.

```
bind-address = 127.0.0.1   →   bind-address = 0.0.0.0
```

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

### 3-5. 접속 확인

**호스트에서** (mysql 클라이언트)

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

`softeer_user`에게는 `softeer`와 시스템 스키마만 보인다. root로 원격 접속을 시도하면 거부된다.

```
$ mysql -h 192.168.64.2 -u root
ERROR 1045 (28000): Access denied for user 'root'@'_gateway' (using password: NO)
```

**VM 안에서**

VM에 로그인해서 `sudo mysql`로 들어가 `softeer` DB와 노트북이 만든 `member`, `orders` 테이블을 확인했다.

![VM에서 sudo mysql로 DB와 테이블을 확인한 화면](images/vm-mysql-show-tables.png)

## 4. 노트북

### 실행 방법

```bash
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
cp .env.example .env          # 실제 접속 정보로 채운다
.venv/bin/jupyter lab W1M2.ipynb
```

노트북은 테이블을 지우고 새로 만드는 것부터 시작하므로, 처음부터 다시 실행해도 같은 결과가 나온다.

### 프로그래밍 요구사항을 지킨 방법

| 요구사항 | 지킨 방법 |
|---|---|
| 드라이버는 PyMySQL | `pymysql.connect`로 접속 |
| CRUD는 SQL로만 | 모든 변경과 조회를 SQL 문으로 실행. pandas는 조회 결과를 표로 출력할 때만 사용 |
| 파라미터 바인딩 | 값이 들어가는 쿼리는 모두 `%s`. f-string이나 `+`로 SQL을 조립하지 않음 |
| 접속 정보를 코드에 쓰지 않기 | `.env`에서 읽음. `.env`는 `.gitignore`에 넣고 `.env.example`만 올림 |
| 커넥션과 커서를 안전하게 닫기 | `with get_connection() as conn`, `with conn.cursor() as cur` |

### 노트북에서 확인한 것

| 항목 | 결과 |
|---|---|
| 중복 이메일로 변경 | UNIQUE 제약으로 오류 1062 발생. 예외를 잡아 롤백 |
| 주문 없는 회원 집계 | `LEFT JOIN` + `COUNT(o.order_id)` + `COALESCE(SUM(...), 0)`으로 0건, 0원으로 출력 |
| 주문 있는 회원 `DELETE` | 외래키 제약으로 오류 1451 발생. 회원과 주문 모두 그대로 남음 |
| 두 번째 INSERT 실패 후 `rollback()` | 주문 건수 12 → 12. 첫 번째 INSERT도 취소됨 |
| 같은 작업을 autocommit ON으로 | 주문 건수 12 → 13. 첫 번째 INSERT가 이미 커밋되어 남음 |
| `' OR '1'='1` 입력 | 바인딩에서는 문자열 값으로 취급되어 아무도 조회되지 않음 |

### 보너스

세 가지 모두 노트북의 8~10절에 실행 결과와 함께 있다.

| 보너스 | 한 일 | 결과 |
|---|---|---|
| SQL Injection 재현 | 입력 `' OR '1'='1`을 f-string으로 조립한 쿼리와 `%s` 바인딩 쿼리에 각각 넣었다. | 조립한 쿼리는 회원 6명 전부 조회, 바인딩은 0건 |
| `mysqldump` 백업과 복원 | `softeer`를 덤프해서 새 DB `softeer_restore`에 복원했다. | `member` 6행, `orders` 12행으로 같고 `CHECKSUM TABLE` 값도 원본과 같다 |
| 재부팅 후 자동 시작 | VM을 재부팅하고 MySQL을 직접 켜지 않은 채 확인했다. | 부팅 8초 뒤에 `active`. `is-enabled`는 `enabled` |

- SQL Injection 재현의 취약한 쿼리는 재현을 위해 일부러 f-string으로 조립한 것이다. 그 밖의 쿼리는 모두 바인딩을 쓴다.
- 백업과 복원은 root 권한이 필요해서(`softeer_user`는 새 DB를 만들 수 없다) 노트북 셀이 ssh로 VM에 접속해 `sudo`로 실행한다. 호스트의 `~/.ssh/config`에 `softeer-vm` 항목이 있어야 이 셀이 동작한다.
- 재부팅 전 부팅 시각은 `07:09:22`, 재부팅 후는 `08:37:57`, MySQL이 실행 상태가 된 시각은 `08:38:06`이다(모두 UTC).

### 회원 삭제 방법: soft delete

외래키 제약을 지키면서 회원을 삭제하는 방법으로 **탈퇴 일시 컬럼(`member.deleted_at`)을 쓰는 soft delete**를 골랐다. 회원 행을 지우지 않고 `deleted_at`에 탈퇴 일시를 기록하며, 활동 중인 회원은 `deleted_at IS NULL`로 조회한다.

고른 이유

- 물리 삭제는 복구가 어렵다. `DELETE`가 커밋되면 되돌릴 방법은 백업 복원뿐이다. soft delete는 `deleted_at`을 다시 `NULL`로 바꾸면 복구된다.
- 주문 이력이 남는다. 주문을 먼저 지우거나 `ON DELETE CASCADE`를 쓰면 회원과 함께 주문 기록도 사라진다.
- 행을 지우지 않으므로 외래키 제약(`ON DELETE RESTRICT`)을 그대로 둘 수 있다. 회원 행을 물리적으로 지우려는 시도는 계속 DB가 막는다.

대가

- 회원을 조회하는 모든 쿼리에 `deleted_at IS NULL` 조건이 필요하다.
- 탈퇴한 회원의 이메일이 UNIQUE 제약에 남아서 같은 이메일로 다시 가입할 수 없다.
- 개인정보를 실제로 지워야 하는 경우에는 별도의 파기 절차가 필요하다.

## 5. 겪었던 문제와 해결 방법

| # | 문제 | 원인 | 해결 |
|---|---|---|---|
| 1 | UTM 화면에 "Display output is not active"만 나옴 | 디스플레이 장치 `virtio-ramfb` | `virtio-gpu-pci`로 변경 |
| 2 | 설치 후 재부팅했더니 설치 화면이 다시 뜸 | ISO가 연결된 채 재부팅 | ISO 드라이브 분리 |
| 3 | 호스트에서 MySQL 접속 거부 (ERROR 2003) | `bind-address`가 `127.0.0.1` | `0.0.0.0`으로 변경 후 재시작 |
| 4 | VM에서 `mysql` 접속 거부 (ERROR 1045) | root가 `auth_socket` 인증 | `sudo mysql` |
| 5 | `ssh-copy-id`가 "Host key verification failed" | 입력을 받을 수 없는 셸에서 실행 | 일반 터미널에서 실행 |
| 6 | Ubuntu 이미지 다운로드가 매우 느림 | 공식 서버 속도 | 다른 미러에서 이어받고 체크섬 대조 |

### 1. UTM 화면에 "Display output is not active"만 나옴
- 상황: VM을 시작했는데 설치 화면 대신 이 문구만 보였다.
- 원인: 디스플레이 장치를 `virtio-ramfb`로 설정했다. 이 장치는 부트로더 단계까지만 출력하고, Ubuntu 커널이 올라온 뒤에는 화면이 끊겼다.
- 해결: 디스플레이 장치를 `virtio-gpu-pci`로 바꾸고 다시 시작했다. 부팅 메뉴가 넘어가는 30초 정도는 같은 문구가 보이지만, 커널이 뜨면 화면이 나온다.

### 2. 설치 후 재부팅했더니 설치 화면이 다시 뜸
- 상황: 설치를 마치고 Reboot Now를 눌렀는데 설치 프로그램이 다시 시작됐다.
- 원인: 설치 ISO가 VM에 연결된 채로 재부팅해서 디스크가 아니라 ISO로 다시 부팅됐다.
- 해결: VM을 끄고 ISO 드라이브를 분리한 뒤 다시 켰다. 첫 설치는 이미 디스크에 끝나 있었고, 설치 프로그램은 디스크에 쓰기 전 단계였기 때문에 재설치는 필요 없었다.

### 3. 호스트에서 MySQL 접속 거부 (ERROR 2003)
- 상황: DB와 사용자를 만든 직후 호스트에서 접속했더니 거부됐다.
  ```
  ERROR 2003 (HY000): Can't connect to MySQL server on '192.168.64.2:3306' (61)
  ```
- 원인: `ss -tlnp`로 보니 MySQL이 `127.0.0.1:3306`에서만 대기하고 있었다. 계정이나 비밀번호 문제가 아니라, VM 밖에서 오는 연결을 아예 받지 않는 상태였다.
- 해결: `bind-address`를 `0.0.0.0`으로 바꾸고 MySQL을 재시작했다.

### 4. VM에서 `mysql`만 입력하면 접속 거부 (ERROR 1045)
- 상황: VM에 로그인해서 `mysql`을 실행했더니 거부됐다. (3-5 스크린샷의 첫 명령)
  ```
  ERROR 1045 (28000): Access denied for user 'softeer'@'localhost' (using password: NO)
  ```
- 원인: `mysql`은 리눅스 로그인 계정 이름(`softeer`)으로 접속을 시도하는데, MySQL에는 `softeer@localhost`라는 계정이 없다. MySQL의 root는 `auth_socket` 인증이라 리눅스의 root 권한으로 실행해야만 들어갈 수 있다.
- 해결: `sudo mysql`로 접속했다.
- 3번과의 차이: 2003은 서버에 연결 자체가 안 된 것이고, 1045는 연결은 됐지만 계정 인증에서 거부된 것이다.

### 5. `ssh-copy-id`가 "Host key verification failed"로 실패
- 원인: 키보드 입력을 받을 수 없는 비대화형 셸에서 실행해서, 처음 접속하는 호스트의 지문 확인(yes/no)과 비밀번호 입력에 답할 수 없었다.
- 해결: 일반 터미널에서 다시 실행했다.

### 6. Ubuntu 이미지 다운로드가 매우 느림
- 상황: 공식 서버(cdimage.ubuntu.com)에서 3GB 이미지를 받는데 초당 0.2~1MB였다.
- 확인: 다른 서버로는 초당 6MB 이상 나와서 회선이 아니라 공식 서버 쪽이 느린 것이었다. 국내 KAIST 미러는 26.04.1이 아직 없었다.
- 해결: 같은 파일이 있는 다른 미러에서 이어받았고(`curl -C -`), 공식 `SHA256SUMS`의 값과 체크섬이 일치하는지 확인했다.

### 참고
- **ARM64 이미지**: Apple Silicon에서 AMD64 이미지를 쓰면 CPU를 에뮬레이션해서 매우 느리다. `ubuntu-26.04.1-live-server-arm64.iso`를 받아 가상화(하이퍼바이저 가속)로 실행했다.
- **DB의 시각**: `joined_at`, `ordered_at`, `deleted_at`은 UTC로 저장하기로 정했다. 기본값을 `UTC_TIMESTAMP()`로 걸어서 서버 시간대와 상관없이 UTC가 들어간다. 그래서 노트북에 보이는 시각은 한국 시각보다 9시간 이르다.

## 6. 작업 방식: 결정은 내가, 실행은 AI가

이 미션은 AI 코딩 도구(Claude Code)를 써서 진행했다. 무엇을 어떻게 할지는 내가 정했고, 명령 실행과 코드 작성은 AI에게 시켰다. 아래에 구분해서 적는다.

### 내가 정한 것

| 결정 | 내용 |
|---|---|
| 가상화 도구 | UTM을 쓴다. Docker, WSL, Multipass는 쓰지 않는다. |
| 게스트 OS | Ubuntu Server 26.04 LTS. AI가 자료가 많다는 이유로 24.04를 받기 시작한 것을 26.04로 바꾸게 했다. |
| VM 사양 | vCPU 2, 메모리 4GB, 디스크 20GB |
| 네트워크 | Shared Network(NAT) 하나, 포트포워딩 없음. Host-only는 쓰지 않는다. 기준은 2장에 적었다. |
| 접속 방식 | 호스트에서 VM IP로 SSH(22)와 MySQL(3306)에 접속한다. |
| 회원 삭제 방법 | soft delete. AI의 초안은 "주문을 먼저 삭제"였는데, 물리 삭제는 복구가 어렵다고 판단해서 바꾸게 했다. |
| 컬럼 타입과 제약조건 | 아래 표. AI의 초안을 보고 항목별로 다시 정했다. |
| 이 문서 | AI를 쓴 범위를 숨기지 않고 적기로 했다. |

**컬럼 타입과 제약조건**

| 항목 | 정한 값 | 이유 |
|---|---|---|
| 회원 번호, 주문 번호 | `BIGINT UNSIGNED` | 번호가 계속 늘어나면 `INT`의 최대값을 넘어갈 수 있다. |
| 이름, 이메일, 상품명 | `VARCHAR(255)` | 길어도 255자는 넘기지 않을 것이다. |
| 수량 | `INT UNSIGNED`, `CHECK (quantity > 0)` | 수량은 음수가 될 수 없다. 처음에는 `>= 0`으로 정했는데, 음수는 `UNSIGNED`가 이미 막아서 그 조건은 중복이었다. 0개짜리 주문을 막도록 `> 0`으로 정했다. |
| 금액 | `DECIMAL(12, 2)`, `CHECK (amount >= 0)` | 금액은 음수가 될 수 없다. |
| 가입일시, 주문일시 | `DATETIME`, UTC 기준 | 일시는 UTC로 통일해서 저장한다. |
| 외래키 | `ON DELETE RESTRICT` 명시 | MySQL의 기본 동작과 같아서 꼭 적어야 하는지 고민했다. 적어 두면 "주문이 있는 회원은 지울 수 없다"는 의도가 드러나고 soft delete와도 맞아서 명시하기로 했다. |

AI의 초안과 달라진 점: 이름과 상품명은 `VARCHAR(50)`, `VARCHAR(100)`에서 `VARCHAR(255)`로, 일시의 기본값은 서버 시간대를 따르는 `CURRENT_TIMESTAMP`에서 `UTC_TIMESTAMP()`로 바꿨다. 나머지 항목은 초안의 값을 검토해서 그대로 두기로 했다. `UNSIGNED`와 `CHECK`가 겹친다는 점과 `ON DELETE RESTRICT`가 기본 동작이라는 점은 AI의 설명으로 알았다.

### 내가 직접 한 것

- **Ubuntu 설치**: 설치 화면(프록시, 프로필, OpenSSH 서버 체크, snap 선택 등)을 진행했다. 각 단계에서 무엇을 고를지는 AI에게 물어봤다.
- **ssh 설정**: 호스트 터미널에서 `ssh-copy-id`로 키를 등록하고 sudo 설정을 실행했다.
- **VM에서 확인**: VM에 로그인해서 `sudo mysql`로 들어가 DB와 테이블이 실제로 만들어져 있는지 확인했다. (3-5의 스크린샷)
- **노트북 실행**: JupyterLab에서 셀을 직접 실행하며 결과를 확인했다. 다만 제출한 노트북의 출력은, 컬럼 타입을 마지막으로 고친 뒤 AI가 전체를 다시 실행한 결과다.

### AI에게 시킨 것

- **VM 준비**: UTM 설치, Ubuntu 이미지 다운로드와 체크섬 확인, 위 사양대로 VM 생성과 첫 부팅.
- **설치 중 문제 해결**: 화면이 나오지 않던 문제(5장 1번)와 재부팅 후 설치 화면이 다시 뜬 문제(5장 2번)의 원인 확인과 수정.
- **MySQL 설치와 설정**: `apt` 설치, `mysql_secure_installation`, `softeer` DB와 사용자 생성, `bind-address` 변경, 접속 확인. AI가 ssh로 VM에 접속해서 실행했고, 3장의 명령어는 그때 실제로 실행된 명령이다.
- **노트북과 README 작성**: `W1M2.ipynb`의 코드와 설명, 이 README의 초안.
- **보너스**: SQL Injection 재현 코드, `mysqldump` 백업·복원 명령, 재부팅 후 확인 명령은 내가 준 것이다. AI가 테이블과 DB 이름을 이 환경에 맞게 고쳐 노트북에 넣고 실행했다. VM 재부팅도 AI가 ssh로 실행했다.

### AI가 정한 세부 사항

내가 따로 지시하지 않은 세부 값은 AI가 정했고, 그대로 썼다.

- MySQL 설정값: `bind-address`를 `0.0.0.0`으로 둔 것, 계정의 접속 허용 호스트를 `192.168.64.%`로 제한한 것, 비밀번호 정책 MEDIUM
- 노트북의 구성과 예제 데이터
- 노트북의 구성과 예제 데이터
