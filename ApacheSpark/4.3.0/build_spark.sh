#!/bin/bash
# © Copyright IBM Corporation 2026
# LICENSE: Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0)
#
# Instructions:
# Download build script: wget https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/ApacheSpark/4.3.0/build_spark.sh
# Execute build script: bash build_spark.sh    (provide -h for help)

set -e -o pipefail

# Pkg details
PACKAGE_NAME="spark"
PACKAGE_VERSION="4.3.0"

# Staging area
SOURCE_ROOT="$(pwd)"

PATCH_URL="${PATCH_URL:-https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/ApacheSpark/${PACKAGE_VERSION}/patch}"

JAVA_PROVIDED="Temurin17"
JDK17_URL="https://github.com/adoptium/temurin17-binaries/releases/download/jdk-17.0.21.1%2B2/OpenJDK17U-jdk_s390x_linux_hotspot_17.0.21.1_2.tar.gz"
JDK21_URL="https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.9%2B10/OpenJDK21U-jdk_s390x_linux_hotspot_21.0.9_10.tar.gz"

# JDK8 is only used to build leveldbjni
JDK8_URL="https://github.com/ibmruntimes/semeru8-binaries/releases/download/jdk-8.0.512.0/ibm-semeru-open-jdk_s390x_linux_8.0.512.0.tar.gz"

# Maven 3.8.x is used for leveldbjni (old hawtjni plugin) and aircompressor.
# Spark itself is built with the Maven version its ./build/mvn wrapper downloads (3.9.15).
MAVEN_VERSION="3.8.9"
MAVEN_TGZ="apache-maven-${MAVEN_VERSION}-bin.tar.gz"
MAVEN_HOME_38="${SOURCE_ROOT}/apache-maven-${MAVEN_VERSION}"

FORCE="true"
TESTS="false"
LOG_FILE="${SOURCE_ROOT}/logs/${PACKAGE_NAME}-${PACKAGE_VERSION}-$(date +"%F-%T").log"
BUILD_ENV="${SOURCE_ROOT}/setenv.sh"

trap cleanup 0 1 2 ERR

# Check if directory exists
if [ ! -d "${SOURCE_ROOT}/logs/" ]; then
    mkdir -p "${SOURCE_ROOT}/logs/"
fi

# source os-release file
if [ -f "/etc/os-release" ]; then
    source "/etc/os-release"
fi
DISTRO="$ID-$VERSION_ID"

function prepare() {
    if  command -v "sudo" > /dev/null ;
    then
        printf -- 'Sudo : Yes\n' >> "${LOG_FILE}"
    else
        printf -- 'Sudo : No \n' >> "${LOG_FILE}"
        printf -- 'You can install the same from installing sudo from repository using apt, yum or zypper based on your distro. \n';
        exit 1;
    fi;

    if [[ "$JAVA_PROVIDED" != "Temurin17" && "$JAVA_PROVIDED" != "OpenJDK17"  && "$JAVA_PROVIDED" != "OpenJDK21"  && "$JAVA_PROVIDED" != "Temurin21" ]]; then
        printf "$JAVA_PROVIDED is not supported, Please use valid java from {Temurin17, OpenJDK17, Temurin21, OpenJDK21} only\n"
        exit 1
    fi

    if [[ "$FORCE" == "true" ]] ;
    then
        printf -- 'Force attribute provided hence continuing with install without confirmation message\n' |& tee -a "${LOG_FILE}"
    else
        printf -- "\nAs part of the installation , dependencies would be installed/upgraded.\n";

        while true; do
            read -r -p "Do you want to continue (y/n) ? :  " yn
            case $yn in
                [Yy]* ) printf -- 'User responded with Yes. \n' >> "${LOG_FILE}";
                break;;

                [Nn]* ) exit;;

                *)  echo "Please provide confirmation to proceed.";;
            esac
        done
    fi
    # zero out
    true > "${BUILD_ENV}"
}

function cleanup() {
    # Remove artifacts
    rm -f "${SOURCE_ROOT}/${MAVEN_TGZ}" "${SOURCE_ROOT}/jdk8.tar.gz" \
          "${SOURCE_ROOT}/jdk17.tar.gz" "${SOURCE_ROOT}/jdk21.tar.gz" "${SOURCE_ROOT}/snappy-1.1.4.tar.gz"
    rm -rf "${MAVEN_HOME_38}"
    rm -rf "${SOURCE_ROOT}/snappy-1.1.4"
    rm -rf "${SOURCE_ROOT}/aircompressor"
    rm -rf "${SOURCE_ROOT}/leveldb"
    printf -- "Cleaned up the artifacts\n" >> "${LOG_FILE}"
}

# PySpark (used by the Python UDF/UDTF tests) needs Python >= 3.10; the default python3 is
# 3.6 on SLES 15 and 3.9 on RHEL 9. Install a newer one if the distro provides it (optional).
function installNewerPython() {
    if python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
        return 0
    fi
    for pkg in "$@"; do
        if sudo "${PKG_INSTALL[@]}" "$pkg" |& tee -a "${LOG_FILE}"; then
            return 0
        fi
    done
    printf -- "Note: no newer Python package installed; Python UDF tests will be skipped\n" |& tee -a "${LOG_FILE}"
    return 0
}

# A distro JDK package may not exist on every release (for example OpenJDK 17 on newer releases)
function noDistroJdk() {
    printf -- "%s is not available from the %s repositories. Use the Temurin build of the same Java version (-j Temurin17 or -j Temurin21).\n" "$JAVA_PROVIDED" "$DISTRO"
    exit 1
}

function buildAndInstallAirCompressor() {
    git clone -b "2.0.3" --single-branch https://github.com/airlift/aircompressor.git
    cd aircompressor
    curl -fsSL "${PATCH_URL}/aircompressor.diff" | git apply -
    rm -f .mvn/maven.config
    PATH="${MAVEN_HOME_38}/bin:${PATH}" mvn install -B -V -DskipTests -Dair.check.skip-all
}

function runTests() {
    set +e
    export SPARK_ANSI_SQL_MODE=false
    # Python UDF/UDTF tests need Python >= 3.10 as "python3". SparkSubmitCommandBuilderSuite also
    # requires the Python executable name to be python, python2 or python3, so instead of pointing
    # PYSPARK_PYTHON at python3.11/3.12, put a "python3" link to the newer Python first in PATH
    # (test run only; the system python3 is not changed).
    if ! python3 -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
        NEWER_PY="$(command -v python3.12 || command -v python3.11 || true)"
        if [[ -n "$NEWER_PY" ]]; then
            mkdir -p "${SOURCE_ROOT}/pybin"
            ln -sf "$NEWER_PY" "${SOURCE_ROOT}/pybin/python3"
            ln -sf "$NEWER_PY" "${SOURCE_ROOT}/pybin/python"
            export PATH="${SOURCE_ROOT}/pybin:${PATH}"
        fi
    fi
    export PYSPARK_PYTHON=python3
    printf -- "Using PYSPARK_PYTHON=%s -> %s (%s)\n" "$PYSPARK_PYTHON" "$(command -v python3)" "$(python3 --version 2>&1)"
    # Distro OpenJDKs use the system zlib, which on s390x uses hardware deflate (DFLTCC).
    # Its output is larger than software zlib, which breaks size checks in FileSuite
    # "text files (compressed)". Use software deflate for the test run only.
    export DFLTCC=0
    if [[ "${ID}" == "rhel" && "$JAVA_PROVIDED" == "OpenJDK21" ]]; then
        # Red Hat OpenJDK 21.0.13.1 on s390x: the C2 JIT crashes compiler and test JVMs alike;
        # run the whole test phase with the C1 JIT only (slower, but stable).
        # C1-only mode shrinks the default code cache to 48 MB, which the Spark Connect test
        # server fills ("Out of space in CodeCache"); restore the usual 240 MB-class size.
        export JAVA_TOOL_OPTIONS='-XX:TieredStopAtLevel=1 -XX:ReservedCodeCacheSize=256m'
    fi
    # Fix for TTY related issues when launching the Ammonite REPL in tests.
    ORIG_TERM="$TERM"
    export TERM=vt100
    export MAVEN_OPTS="-Xss64m -Xmx2g -XX:ReservedCodeCacheSize=1g"
    printf -- "Running tests\n"
    cd "${SOURCE_ROOT}/spark"
    script -qefc "./build/mvn -B test -fn -pl '!sql/hive'" /dev/null

    export TERM="$ORIG_TERM"

    set -e
}

function configureAndInstall() {
    printf -- "Configuration and Installation started \n"

    # Set LANG to C.UTF-8 so character set related tests will pass
    export LANG="C.UTF-8"
    printf -- "export LANG=\"${LANG}\"\n"  >> "${BUILD_ENV}"

    # Install JDK8 (required for LevelDB JNI)
    cd "${SOURCE_ROOT}"
    curl -SL -o jdk8.tar.gz "${JDK8_URL}"
    sudo mkdir -p /opt/openjdk/8/
    sudo tar -zxf jdk8.tar.gz -C /opt/openjdk/8/ --strip-components 1
    export JAVA_HOME=/opt/openjdk/8
    printf -- "Install IBM Semeru Runtime 8 success\n"

    if [[ "$JAVA_PROVIDED" == "Temurin17" ]]; then
        cd "${SOURCE_ROOT}"
        sudo mkdir -p /opt/openjdk/17/
        curl -SL -o jdk17.tar.gz "${JDK17_URL}"
        sudo tar -zxf jdk17.tar.gz -C /opt/openjdk/17/ --strip-components 1
        export JAVA_HOME=/opt/openjdk/17
        printf -- "Installation of Eclipse Adoptium Temurin Runtime (Java 17) is successful\n"
    elif [[ "$JAVA_PROVIDED" == "Temurin21" ]]; then
        cd "${SOURCE_ROOT}"
        sudo mkdir -p /opt/openjdk/21/
        curl -SL -o jdk21.tar.gz "${JDK21_URL}"
        sudo tar -zxf jdk21.tar.gz -C /opt/openjdk/21/ --strip-components 1
        export JAVA_HOME=/opt/openjdk/21
        printf -- "Installation of Eclipse Adoptium Temurin Runtime (Java 21) is successful\n"
    elif [[ "$JAVA_PROVIDED" == "OpenJDK17" ]]; then
        if [[ "${ID}" == "ubuntu" ]]; then
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y openjdk-17-jdk || noDistroJdk
            export JAVA_HOME=/usr/lib/jvm/java-17-openjdk-s390x
        elif [[ "${ID}" == "rhel" ]]; then
            sudo yum install -y java-17-openjdk java-17-openjdk-devel || noDistroJdk
            export JAVA_HOME=/usr/lib/jvm/java-17-openjdk
        elif [[ "${ID}" == "sles" ]]; then
            sudo zypper install -y java-17-openjdk java-17-openjdk-devel || noDistroJdk
            export JAVA_HOME=/usr/lib64/jvm/java-17-openjdk-17
        fi
        printf -- "Installation of OpenJDK 17 is successful\n"
    elif [[ "$JAVA_PROVIDED" == "OpenJDK21" ]]; then
        if [[ "${ID}" == "ubuntu" ]]; then
            sudo DEBIAN_FRONTEND=noninteractive apt-get install -y openjdk-21-jdk || noDistroJdk
            export JAVA_HOME=/usr/lib/jvm/java-21-openjdk-s390x
        elif [[ "${ID}" == "rhel" ]]; then
            sudo yum install -y java-21-openjdk java-21-openjdk-devel || noDistroJdk
            export JAVA_HOME=/usr/lib/jvm/java-21-openjdk
        elif [[ "${ID}" == "sles" ]]; then
            sudo zypper install -y java-21-openjdk java-21-openjdk-devel || noDistroJdk
            export JAVA_HOME=/usr/lib64/jvm/java-21-openjdk
        fi
        printf -- "Installation of OpenJDK 21 is successful\n"
    else
        printf "$JAVA_PROVIDED is not supported, Please use valid java from {Temurin17, OpenJDK17, Temurin21, OpenJDK21} only"
        exit 1
    fi
    export PATH="${JAVA_HOME}/bin:${PATH}"
    printf -- "export JAVA_HOME=\"${JAVA_HOME}\"\n" >> "${BUILD_ENV}"
    printf -- "export PATH=\"${PATH}\"\n" >> "${BUILD_ENV}"

    # Install Maven 3.8.x (required for leveldbjni hawtjni plugin and aircompressor)
    # Spark's ./build/mvn wrapper auto-downloads Maven 3.9.15 for the main build
    cd "${SOURCE_ROOT}"
    wget https://archive.apache.org/dist/maven/maven-3/${MAVEN_VERSION}/binaries/${MAVEN_TGZ}
    tar -zxf "${MAVEN_TGZ}"

    # Build Snappy (required for LevelDB); 1.1.4 is the last release with an autotools configure
    cd "${SOURCE_ROOT}"
    wget https://github.com/google/snappy/releases/download/1.1.4/snappy-1.1.4.tar.gz
    tar -zxf snappy-1.1.4.tar.gz
    export SNAPPY_HOME="${SOURCE_ROOT}/snappy-1.1.4"
    cd "${SNAPPY_HOME}"
    ./configure --disable-shared --with-pic
    make
    sudo make install
    export LIBRARY_PATH="${SNAPPY_HOME}"

    # Build LevelDB JNI (Spark 4.3.0 still uses leveldbjni-all 1.8)
    cd "${SOURCE_ROOT}"
    git clone -b s390x https://github.com/linux-on-ibm-z/leveldb.git
    git clone -b leveldbjni-1.8-s390x https://github.com/linux-on-ibm-z/leveldbjni.git
    export LEVELDB_HOME="${SOURCE_ROOT}/leveldb"
    export LEVELDBJNI_HOME="${SOURCE_ROOT}/leveldbjni"
    export C_INCLUDE_PATH="${LIBRARY_PATH}"
    export CPLUS_INCLUDE_PATH="${LIBRARY_PATH}"
    cd "${LEVELDB_HOME}"
    git apply "${LEVELDBJNI_HOME}/leveldb.patch"
    make libleveldb.a
    cd "${LEVELDBJNI_HOME}"
    JAVA_HOME="/opt/openjdk/8" PATH="/opt/openjdk/8/bin:${MAVEN_HOME_38}/bin:${PATH}" mvn -B clean install -P download -Plinux64-s390x -DskipTests
    JAVA_HOME="/opt/openjdk/8" PATH="/opt/openjdk/8/bin:${MAVEN_HOME_38}/bin:${PATH}" jar -xvf "${LEVELDBJNI_HOME}/leveldbjni-linux64-s390x/target/leveldbjni-linux64-s390x-1.8.jar"
    export LD_LIBRARY_PATH="${SOURCE_ROOT}/leveldbjni/META-INF/native/linux64/s390x${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
    printf -- "export LEVELDB_HOME=\"${LEVELDB_HOME}\"\n"  >> "${BUILD_ENV}"
    printf -- "export LEVELDBJNI_HOME=\"${LEVELDBJNI_HOME}\"\n"  >> "${BUILD_ENV}"
    printf -- "export LIBRARY_PATH=\"${LIBRARY_PATH}\"\n"  >> "${BUILD_ENV}"
    printf -- "export C_INCLUDE_PATH=\"${C_INCLUDE_PATH}\"\n"  >> "${BUILD_ENV}"
    printf -- "export CPLUS_INCLUDE_PATH=\"${CPLUS_INCLUDE_PATH}\"\n"  >> "${BUILD_ENV}"
    printf -- "export LD_LIBRARY_PATH=\"${LD_LIBRARY_PATH}\"\n" >> "${BUILD_ENV}"

    cd "${SOURCE_ROOT}"
    buildAndInstallAirCompressor

    cd "${SOURCE_ROOT}"
    git clone -b v"${PACKAGE_VERSION}" --depth 1 https://github.com/apache/spark.git
    printf -- 'Download source code success \n'

    cd "${SOURCE_ROOT}/spark"
    curl -fsSL "${PATCH_URL}/spark.diff" | git apply -
    curl -fsSL "${PATCH_URL}/disabledTests.diff" | git apply -
    export MAVEN_OPTS="-Xss64m -Xmx2g -XX:ReservedCodeCacheSize=1g"
    # Build Apache Spark
    cd "${SOURCE_ROOT}/spark"
    export SPARK_ANSI_SQL_MODE=false
    if [[ "${ID}" == "rhel" && "$JAVA_PROVIDED" == "OpenJDK21" ]]; then
        # Red Hat OpenJDK 21.0.13.1 on s390x: the C2 JIT crashes (SIGSEGV in PhaseOutput, on different
        # methods each time) while the Scala compiler runs. Use only the C1 JIT for the build.
        JAVA_TOOL_OPTIONS='-XX:TieredStopAtLevel=1 -XX:ReservedCodeCacheSize=256m' ./build/mvn -B -DskipTests clean install
    else
        ./build/mvn -B -DskipTests clean install
    fi
    printf -- 'Build Apache Spark success \n'

    if [[ "$TESTS" == "true" ]]; then
        runTests
    fi

    #cleanup
}

function logDetails() {
    printf -- '**************************** SYSTEM DETAILS *******************************************\n' >"${LOG_FILE}"

    if [ -f "/etc/os-release" ]; then
        cat "/etc/os-release" >> "${LOG_FILE}"
    fi

    cat /proc/version >>"${LOG_FILE}"
    printf -- '**************************************************************************************\n' >>"${LOG_FILE}"
    printf -- "Detected %s \n" "$PRETTY_NAME"
    printf -- "Request details : PACKAGE NAME= %s, VERSION= %s JDK= %s\n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$JAVA_PROVIDED" |& tee -a "${LOG_FILE}"
}

# Print the usage message
function printHelp() {
    echo
    echo "Usage: "
    echo " bash build_spark.sh  [-d debug] [-y install-without-confirmation] [-t run test cases] [-j Java to use from {Temurin17, OpenJDK17, Temurin21, OpenJDK21}]"
    echo " default: If no -j specified, Temurin17 will be installed"
    echo
}


while getopts "h?dytj:" opt; do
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
        j)
            JAVA_PROVIDED="$OPTARG"
            ;;
    esac
done

function gettingStarted() {
    printf -- '\n****************************************************************************************************\n'
    printf -- "\n*Getting Started * \n"
    printf -- "Run following commands to get started: \n"
    printf -- "%s/spark/bin/spark-shell \n\n" "${SOURCE_ROOT}"
    printf -- "Note: Environment Variables needed have been added to setenv.sh\n"
    printf -- "Note: To set the Environment Variables needed for Spark, please run: source \"%s/setenv.sh\" \n" "${SOURCE_ROOT}"
    printf -- "For more help visit https://spark.apache.org/docs/latest/spark-standalone.html \n"
    printf -- '******************************************************************************************************\n'
}

logDetails
prepare #Check Prequisites

case "$DISTRO" in
    "rhel-9.6" | "rhel-9.8" | "rhel-10.0" | "rhel-10.2")
        printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "${LOG_FILE}"
        printf -- "Installing dependencies... it may take some time.\n"
        sudo yum groupinstall -y 'Development Tools'  |& tee -a "${LOG_FILE}"
        sudo yum install -y --allowerasing rpmdevtools wget tar git libtool autoconf make curl python3 flex gcc redhat-rpm-config rpm-build pkgconfig gettext automake gdb bison gcc-c++ binutils procps-ng zip util-linux |& tee -a "${LOG_FILE}"
        sudo yum install -y python-unversioned-command |& tee -a "${LOG_FILE}"
        PKG_INSTALL=(yum install -y)
        installNewerPython python3.12 python3.11
        configureAndInstall |& tee -a "${LOG_FILE}"
        ;;

    "sles-15.7" | "sles-16.0")
        printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "${LOG_FILE}"
        printf -- "Installing dependencies... it may take some time.\n"
        sudo zypper install -y wget tar git libtool autoconf curl gcc make gcc-c++ zip unzip gzip gawk python3 procps util-linux |& tee -a "${LOG_FILE}"
        PKG_INSTALL=(zypper install -y)
        installNewerPython python312 python311
        configureAndInstall |& tee -a "${LOG_FILE}"
        ;;

    "ubuntu-22.04" | "ubuntu-24.04")
        printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" |& tee -a "${LOG_FILE}"
        printf -- "Installing dependencies... it may take some time.\n"
        sudo apt-get update
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y wget tar git libtool autoconf build-essential curl apt-transport-https cmake python3 python-is-python3 procps zip bsdutils |& tee -a "${LOG_FILE}"
        configureAndInstall |& tee -a "${LOG_FILE}"
        ;;

    *)
        printf -- "%s not supported \n" "$DISTRO" |& tee -a "${LOG_FILE}"
        exit 1
        ;;
esac

gettingStarted |& tee -a "${LOG_FILE}"

# There are TTY related issues when launching the Ammonite REPL in tests so try to reset to sane values.
stty sane || true
