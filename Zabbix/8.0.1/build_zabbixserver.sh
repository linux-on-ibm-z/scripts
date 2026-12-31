#!/usr/bin/env bash
# © Copyright IBM Corporation 2026.
# LICENSE: Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0)
#
# Instructions:
# Download build script: wget https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Zabbix/8.0.1/build_zabbixserver.sh
# Execute build script: bash build_zabbixserver.sh    (provide -h for help)

set -e -o pipefail

PACKAGE_NAME="zabbixserver"
URL_NAME="zabbix"
PACKAGE_VERSION="8.0.1"
PATCH_URL="https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Zabbix/${PACKAGE_VERSION}/patch"
SOURCE_DIR="${URL_NAME}-${PACKAGE_VERSION}"
CURDIR="$(pwd)"
BUILD_DIR="$(pwd)"
PREFIX="/usr/local"
CMAKE=$PREFIX/bin/cmake

FORCE="false"
TESTS="false"
SKIP="false"
source "/etc/os-release"
DISTRO="$ID-$VERSION_ID"
LOG_FILE="$CURDIR/logs/${PACKAGE_NAME}-${PACKAGE_VERSION}-${DISTRO}-$(date +"%F-%T").log"

#Check if directory exists
if [ ! -d "$CURDIR/logs" ]; then
  mkdir -p "$CURDIR/logs"
fi

#==============================================================================

error() { echo "Error: ${*}"; exit 1; }
errlog() { echo "Error: ${*}" |& tee -a "$LOG_FILE"; exit 1; }

msg() { echo "${*}"; }
log() { echo "${*}" >> "$LOG_FILE"; }
msglog() { echo "${*}" |& tee -a "$LOG_FILE"; }


trap cleanup 0 1 2 ERR

#==============================================================================


function checkPrequisites() {
  if command -v "sudo" >/dev/null; then
    printf -- 'Sudo : Yes\n' >>"$LOG_FILE"
  else
    printf -- 'Sudo : No \n' >>"$LOG_FILE"
    printf -- 'Sudo is required. Please install it using apt, yum or zypper based on your distro. \n'
    exit 1
  fi

  if [[ "$FORCE" == "true" ]]; then
    printf -- 'Force attribute provided hence continuing with install without confirmation message\n' |& tee -a "$LOG_FILE"
  else
    # Ask user for prerequisite installation
    printf -- "\nAs part of the installation , dependencies would be installed/upgraded.\n"
    while true; do
      read -r -p "Do you want to continue (y/n) ? :  " yn
      case $yn in
      [Yy]*)
        printf -- 'User responded with Yes. \n' >>"$LOG_FILE"
        break
        ;;
      [Nn]*) exit ;;
      *) echo "Please provide confirmation to proceed." ;;
      esac
    done
  fi
}

function cleanup() {
  cd $BUILD_DIR

  if [ -d cmocka ]; then
    sudo rm -rf cmocka
  fi

  printf -- 'Cleaned up the artifacts\n' >>"$LOG_FILE"
}

function runTest() {
  set -e
	if [[ "$TESTS" == "true" ]]; then
		printf -- "TEST Flag is set , Continue with running test \n"
		cd "$BUILD_DIR/$SOURCE_DIR"
		TZ=Europe/Riga make tests
		printf -- "Tests completed. \n"
	fi
}

function configureAndInstall() {
  printf -- 'Configuration and Installation started \n'
  printf -- 'Configuing zabbix user... \n'
  
  if [[ "$ID" == "rhel" ]]; then
    sudo groupadd --system zabbix || echo "group already exists"
    sudo useradd --system -g zabbix -d /usr/lib/zabbix -s /sbin/nologin -c "Zabbix Monitoring System" zabbix || echo "user already exists"
  fi
  
  if [[ "$ID" == "sles" ]]; then
    sudo groupadd --system zabbix || echo "group already exists"
    sudo useradd --system -g zabbix -d /usr/lib/zabbix -s /sbin/nologin -c "Zabbix Monitoring System" zabbix || echo "user already exists"
  fi
  
  if [[ "$ID" == "ubuntu" ]]; then
    sudo addgroup --system --quiet zabbix || echo "group already exists"
    sudo adduser --quiet --system --disabled-login --ingroup zabbix --home /var/lib/zabbix --no-create-home zabbix || echo "user already exists"
    
    sudo locale-gen en_US en_US.UTF-8
    sudo dpkg-reconfigure -f noninteractive locales  
    LANG='en_US.UTF-8'
    LANGUAGE='en_US.UTF-8'
  fi

  #Download and install zabbix server
  printf -- 'Build and install Zabbix server... \n'
  cd "$BUILD_DIR"
  if [[ ! -d "$SOURCE_DIR/.git" ]]; then
    rm -rf "$SOURCE_DIR"
    git clone --branch "$PACKAGE_VERSION" --depth 1 https://github.com/zabbix/zabbix.git "$SOURCE_DIR"
    curl -sSL "$PATCH_URL/zabbix.patch" -o "$SOURCE_DIR/zabbix.patch"
    (cd "$SOURCE_DIR" && patch -p1 < zabbix.patch && rm -f zabbix.patch)
  fi
  cd "$SOURCE_DIR"
  export CFLAGS="-std=gnu99"
  case "$DISTRO" in
  "rhel-9.6" | "rhel-9.8" | "rhel-10.0" | "rhel-10.2")
    export LDFLAGS="-L/usr/lib64/mysql"
    ;;
  esac
  ./bootstrap.sh tests
  ./configure --enable-server --enable-agent --enable-proxy --with-mysql --with-unixodbc --enable-ipv6 --with-net-snmp --with-libcurl --with-libxml2 --with-libpcre2

  # automake 1.15.1 (SLES 15) does not expand $(top_srcdir) when creating dependency files,
  # so create the ones included as $(top_srcdir)/<path>/.deps/<name>.Po
  if [[ "$DISTRO" == "sles-15.7" ]]; then
      grep -rhoE '^include \$\(top_srcdir\)/[^ ]+\.Po$' --include=Makefile tests src | sort -u | \
      sed -e 's#^include \$(top_srcdir)/##' -e 's#\$(DEPDIR)#.deps#' | while read -r depfile; do
      mkdir -p "$(dirname "$depfile")"
      [ -f "$depfile" ] || echo "# dummy" > "$depfile"
    done
  fi

  # Installation
  make -j"$(nproc)"
  make dbschema -j"$(nproc)"
  sudo make install
  
  #run tests
  runTest

  #display getting started info
  gettingStarted

  #cleanup
  if [[ "$SKIP" != "true" ]]; then
	cleanup
	# To remove color prefixes from log
  sed -i 's/\x1b\[[0-9;]*m//g' $LOG_FILE
  fi
}

#==============================================================================
buildCmocka()
{
  printf -- 'Building cmocka... \n'
  cd "$CURDIR"
  if [ ! -d cmocka ]; then
    git clone -b cmocka-1.1.7 https://gitlab.com/cmocka/cmocka.git
  fi
  cd cmocka
  mkdir -p build
  cd build
  cmake -DCMAKE_INSTALL_PREFIX=/usr ..
  sudo make install
}

function logDetails() {
  printf -- '**************************** SYSTEM DETAILS *************************************************************\n' >"$LOG_FILE"

  if [ -f "/etc/os-release" ]; then
    cat "/etc/os-release" >>"$LOG_FILE"
  fi

  cat /proc/version >>"$LOG_FILE"
  printf -- '*********************************************************************************************************\n' >>"$LOG_FILE"

  printf -- "Detected %s \n" "$PRETTY_NAME"
  printf -- "Request details : PACKAGE NAME= %s , VERSION= %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" |& tee -a "$LOG_FILE"
}

# Print the usage message
function printHelp() {
  echo
  echo "Usage: "
  echo "  bash build_zabbixserver.sh [-d debug] [-y install-without-confirmation] [-t run-tests] [-s skip-cleanup]"
  echo
}

while getopts "h?dyts" opt; do
  case "$opt" in
  h | \?)
    printHelp
    exit 0
    ;;
  d)
    set -x
    ;;
  y)
    FORCE="true"
    ;;
  t)
		TESTS="true"
		;;
  s)
	SKIP="true"
	;;
  esac
done

function gettingStarted() {
  printf -- "\n* Getting Started * \n"
  printf -- " Follow the official guide given [here](https://www.zabbix.com/documentation/8.0/en/manual/concepts/server) to verify the installation. \n"
  printf -- "\n\nReference: \n"
  printf -- " More information can be found here : https://www.zabbix.com/documentation/8.0/manual/installation\n"
  printf -- '\n'
  printf -- ""
}

###############################################################################################################

logDetails
checkPrequisites #Check Prequisites

case "$DISTRO" in
"rhel-8.10")
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  export LC_CTYPE="en_US.UTF-8"
  cat > MariaDB.repo <<'EOF'
# MariaDB 10.11 RedHatEnterpriseLinux repository list - created 2023-07-14 14:59 UTC
# https://mariadb.org/download/
[mariadb]
name = MariaDB
# rpm.mariadb.org is a dynamic mirror if your preferred mirror goes offline. See https://mariadb.org/mirrorbits/ for details.
baseurl = https://rpm.mariadb.org/10.11/rhel/$releasever/$basearch
# baseurl = https://mirror.its.dal.ca/mariadb/yum/10.11/rhel/$releasever/$basearch
module_hotfixes = 1
gpgkey = https://rpm.mariadb.org/RPM-GPG-KEY-MariaDB
# gpgkey = https://mirror.its.dal.ca/mariadb/yum/RPM-GPG-KEY-MariaDB
gpgcheck = 1
EOF
  sudo mv MariaDB.repo /etc/yum.repos.d/
  sudo yum install -y autoconf libtool cmake openssl-devel libcurl libcurl-devel libxml2 libxml2-devel readline readline-devel \
  libzip-devel libzip nginx openssl pkgconf zlib-devel bzip2 sqlite-libs sqlite-devel oniguruma oniguruma-devel libpq-devel \
  git curl tar  gcc-toolset-10-gcc gcc-toolset-10-gcc-c++ binutils wget  \
  initscripts httpd vim pcre pcre-devel pcre2-devel make net-snmp net-snmp-devel httpd-devel \
  git libxml2-devel libjpeg-devel libpng-devel freetype freetype-devel openldap openldap-devel \
  libevent-devel libyaml-devel perl-IPC-Run3 bzip2-devel curl-devel \
  enchant-devel gmp-devel krb5-devel postgresql-devel aspell-devel cyrus-sasl-devel libXpm-devel libxslt-devel \
  recode-devel  gdbm-devel libdb-devel automake patch pkgconfig perl-YAML-LibYAML perl-Path-Tiny \
  ncurses-devel boost-devel check-devel php-fpm perl-Test-Simple perl-Time-HiRes  pam-devel hostname unixODBC-devel \
  bison aspell MariaDB-server MariaDB-client mysql-devel |& tee -a "$LOG_FILE"
  sudo yum groupinstall -y 'Development Tools' |& tee -a "$LOG_FILE"
  buildCmocka |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

"rhel-9.6" | "rhel-9.8")
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  sudo yum install -y yum-utils |& tee -a "$LOG_FILE"
  sudo yum-config-manager --enable codeready-builder-for-rhel-9-s390x-rpms |& tee -a "$LOG_FILE"
  sudo dnf install -y initscripts httpd tar wget curl vim gcc make net-snmp net-snmp-devel php-mysqlnd mysql-libs git \
        php libcurl-devel libxml2-devel php-xml php-gd php-bcmath php-mbstring php-ldap php-json libevent-devel unixODBC-devel \
        pcre-devel pcre2-devel policycoreutils-python-utils automake pkgconfig libcmocka-devel libyaml-devel perl-YAML-LibYAML \
        libpath_utils-devel perl-IPC-Run3 perl-Path-Tiny mariadb mariadb-server mysql-devel perl-Time-HiRes |& tee -a "$LOG_FILE"
  sudo yum groupinstall -y 'Development Tools' |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

"rhel-10.0" | "rhel-10.2")
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  sudo yum install -y yum-utils |& tee -a "$LOG_FILE"
  sudo yum-config-manager --enable codeready-builder-for-rhel-10-s390x-rpms |& tee -a "$LOG_FILE"
  sudo dnf install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm |& tee -a "$LOG_FILE"
  sudo dnf install -y initscripts httpd tar wget curl vim gcc make net-snmp net-snmp-devel php-mysqlnd git \
        php libcurl-devel libxml2-devel php-xml php-gd php-bcmath php-mbstring php-ldap php-json libevent-devel unixODBC-devel \
         pcre2-devel policycoreutils-python-utils automake pkgconfig libcmocka-devel libyaml-devel perl-YAML-LibYAML \
        libpath_utils-devel perl-IPC-Run3 perl-Path-Tiny mariadb mariadb-server mysql8.4-devel mysql8.4-libs perl-Time-HiRes --allowerasing --nobest --skip-broken |& tee -a "$LOG_FILE"
  sudo yum groupinstall -y 'Development Tools' |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

"sles-15.7")
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  sudo zypper install -y wget tar curl vim gcc make net-snmp net-snmp-devel net-tools git apache2 apache2-devel mariadb \
        libmariadbd-devel apache2-mod_php8 php8 php8-mysql php8-xmlreader php8-xmlwriter php8-gd php8-bcmath php8-mbstring \
        php8-ctype php8-sockets php8-gettext libcurl-devel libxml2-2 libxml2-devel openldap2-devel php8-ldap unixODBC-devel \
        libevent-devel pcre-devel pcre2-devel awk gzip automake cmake libyaml-devel perl-YAML-LibYAML perl-Path-Tiny perl-IPC-Run3 patch \
        glibc-locale |& tee -a "$LOG_FILE"
  export LC_CTYPE="en_US.UTF-8"

  buildCmocka |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

"sles-16.0")
  printf -- "Installing %s %s for %s \n" \
    "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"

  printf -- 'Installing the dependencies for Zabbix server from repository \n' \
    |& tee -a "$LOG_FILE"

  sudo zypper install -y wget tar curl vim gcc make net-snmp net-snmp-devel net-tools git apache2 apache2-devel mariadb \
        libmariadbd-devel apache2-mod_php8 php8 php8-mysql php8-xmlreader php8-xmlwriter php8-gd php8-bcmath php8-mbstring \
        php8-ctype php8-sockets php8-gettext libcurl-devel libxml2-2 libxml2-devel openldap2_6-devel php8-ldap unixODBC-devel \
        libevent-devel pcre-devel pcre2-devel awk gzip automake cmake libyaml-devel perl-YAML-LibYAML perl-Path-Tiny perl-IPC-Run3 patch \
        glibc-locale glibc-gconv-modules-extra libopenssl3 |& tee -a "$LOG_FILE"

  export LC_CTYPE="en_US.UTF-8"

  buildCmocka |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;
  
"ubuntu-22.04") 
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  sudo apt-get update >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get -y install wget curl vim gcc make pkg-config snmp snmptrapd ceph locales libmariadbd-dev libxml2-dev \
        libsnmp-dev libcurl4 libcurl4-openssl-dev git apache2 php php-mysql libapache2-mod-php mysql-server php8.1-xml \
        php8.1-gd php-bcmath php-mbstring php8.1-ldap libevent-dev libpcre3-dev libpcre2-dev automake pkg-config libcmocka-dev unixodbc-dev \
        libyaml-dev libyaml-libyaml-perl libpath-tiny-perl libipc-run3-perl build-essential |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

"ubuntu-24.04")
  printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "$LOG_FILE"
  printf -- 'Installing the dependencies for Zabbix server from repository \n' |& tee -a "$LOG_FILE"
  sudo apt-get update >/dev/null
  sudo DEBIAN_FRONTEND=noninteractive apt-get -y install wget curl vim gcc make pkg-config snmp snmptrapd ceph locales libmariadbd-dev libxml2-dev \
      libsnmp-dev libcurl4 libcurl4-openssl-dev git apache2 php php-mysql libapache2-mod-php mysql-server php8.3-xml \
      php8.3-gd php-bcmath php-mbstring php8.3-ldap libevent-dev libpcre3-dev libpcre2-dev automake pkg-config libcmocka-dev unixodbc-dev \
      libyaml-dev libyaml-libyaml-perl libpath-tiny-perl libipc-run3-perl build-essential |& tee -a "$LOG_FILE"
  configureAndInstall |& tee -a "$LOG_FILE"
  ;;

*)
  printf -- "%s not supported \n" "$DISTRO" |& tee -a "$LOG_FILE"
  exit 1
  ;;
esac

