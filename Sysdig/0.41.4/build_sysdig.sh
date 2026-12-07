#!/bin/bash
# © Copyright IBM Corporation 2026.
# LICENSE: Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0)
#
# Instructions:
# Download build script: wget https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Sysdig/0.41.4/build_sysdig.sh
# Execute build script: bash build_sysdig.sh    (provide -h for help)
set -e -o pipefail
PACKAGE_NAME="sysdig"
PACKAGE_VERSION="0.41.4"
PLUGINS_VERSION="0.6.0" #http://github.com/draios/sysdig/blob/0.41.4/cmake/modules/container_plugin.cmake#L20
export SOURCE_ROOT="$(pwd)"
TEST_USER="$(whoami)"
FORCE="false"
TESTS="false"
PATCH_URL="${PATCH_URL:-https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Sysdig/$PACKAGE_VERSION/patch}"

source "/etc/os-release"
DISTRO="$ID-$VERSION_ID"
LOG_FILE="$SOURCE_ROOT/logs/${PACKAGE_NAME}-${PACKAGE_VERSION}-${DISTRO}-$(date +"%F-%T").log"

trap cleanup 0 1 2 ERR
#Check if directory exists
if [ ! -d "$SOURCE_ROOT/logs/" ]; then
    mkdir -p "$SOURCE_ROOT/logs/"
fi

function prepare() {
    if [[ "$FORCE" == "true" ]]; then
        printf -- 'Force attribute provided hence continuing with install without confirmation message\n' | tee -a "$LOG_FILE"
    else
        printf -- 'As part of the installation, dependencies would be installed/upgraded.\n'
        while true; do
            read -r -p "Do you want to continue (y/n) ? :  " yn
            case $yn in
            [Yy]*)
                break
                ;;
            [Nn]*) exit ;;
            *) echo "Please provide Correct input to proceed." ;;
            esac
        done
    fi
}
function cleanup() {
    printf -- '\nCleaned up the artifacts\n'
    sudo rm -rf $SOURCE_ROOT/go"$GO_VERSION".linux-s390x.tar.gz  $SOURCE_ROOT/container_plugin_cmake.patch
}

function configureAndInstall() {
    printf -- '\nConfiguration and Installation started \n'
    printf -- 'User responded with Yes. \n'
    printf -- 'Building dependencies\n'
    
    # Build container plugin
    buildContainerPlugin

    printf -- '\nDownloading Sysdig source. \n'
    cd "${SOURCE_ROOT}"
    git clone -b $PACKAGE_VERSION https://github.com/draios/sysdig.git
    cd sysdig

    wget -O $SOURCE_ROOT/container_plugin_cmake.patch $PATCH_URL/container_plugin_cmake.patch
    sed -i "s#SOURCE_ROOT_PATH#$SOURCE_ROOT#g" $SOURCE_ROOT/container_plugin_cmake.patch
    git apply $SOURCE_ROOT/container_plugin_cmake.patch

    mkdir build && cd build
    printf -- '\nStarting Sysdig build. \n'

    if [[ "$DISTRO" == "rhel-8.10" ]]; then
        cmake -DCREATE_TEST_TARGETS=ON -DUSE_BUNDLED_DEPS=ON -DBUILD_SYSDIG_MODERN_BPF=OFF -DSYSDIG_VERSION=$PACKAGE_VERSION ..
    elif [[ "$DISTRO" == "rhel-9.6" ]] || [[ "$DISTRO" == "rhel-9.8" ]] || [[ "$DISTRO" == "rhel-10.0" ]] || [[ "$DISTRO" == "rhel-10.2" ]]; then
        cmake -DCREATE_TEST_TARGETS=ON -DUSE_BUNDLED_DEPS=ON -DSYSDIG_VERSION=$PACKAGE_VERSION ..
    elif [[ "$DISTRO" == "sles-15.7" ]]; then
        cmake -DCMAKE_C_COMPILER=/usr/bin/gcc-14 -DCMAKE_CXX_COMPILER=/usr/bin/g++-14 -DMODERN_CLANG_EXE=/usr/bin/clang-19 -DCREATE_TEST_TARGETS=ON -DUSE_BUNDLED_DEPS=ON -DSYSDIG_VERSION=$PACKAGE_VERSION ..
    elif [[ "$DISTRO" == "sles-16.0" ]]; then
        # USE_BUNDLED_NCURSES=OFF: the bundled ncurses is configured --without-cxx and on
        #   SLES 16 its configure sets NCURSES_ENABLE_STDBOOL_H=0, which makes curses.h
        #   '#define bool NCURSES_BOOL' (an int) and breaks csysdig's C++ virtual overrides.
        #   The distro ncurses-devel header handles C++ correctly.
        # CMAKE_CXX_FLAGS=-include cstdint: bundled yaml-cpp 0.8.0 uses uint16_t/uint32_t in
        #   src/emitterutils.cpp without including <cstdint>, which GCC 15 no longer pulls in
        #   transitively.
        # BUILD_SYSDIG_MODERN_BPF=OFF: the modern BPF probe requires clang 12 or later,
        #   which SUSE does not provide for SLES 16 on s390x. The base product ships the
        #   LLVM 19 runtime libraries only, and SUSE Package Hub 16.0 builds clang/llvm
        #   for x86-64 only. Sysdig uses the scap kernel module instead.
        cmake -DCREATE_TEST_TARGETS=ON -DUSE_BUNDLED_DEPS=ON -DUSE_BUNDLED_NCURSES=OFF -DBUILD_SYSDIG_MODERN_BPF=OFF -DCMAKE_CXX_FLAGS="-include cstdint" -DSYSDIG_VERSION=$PACKAGE_VERSION ..
    elif [[ "$DISTRO" == "ubuntu-22.04" ]] || [[ "$DISTRO" == "ubuntu-24.04" ]]; then
        cmake -DCREATE_TEST_TARGETS=ON -DUSE_BUNDLED_DEPS=ON -DSYSDIG_VERSION=$PACKAGE_VERSION ..
    else
        printf -- "%s not supported \n" "$DISTRO" | tee -a "$LOG_FILE"
        exit 1
    fi

    # The scap driver assigns to pgprot_val() as an lvalue, which fails on kernels where
    # s390x defines pgprot_val() as an inline function rather than a macro (RHEL 9.8 and
    # later). Fixed upstream in falcosecurity/libs PR #2943, which is not in the driver
    # version pinned by Sysdig 0.41.4.
    # cmake downloads the driver sources and copies them into the build tree with
    # configure_file(), so the download is patched here and cmake is re-run to refresh
    # the copies before building.
    DRIVER_SRC_DIR="$SOURCE_ROOT/sysdig/build/driver-repo/driver-prefix/src"
    printf -- '\nApplying pgprot_val lvalue fix to the scap driver. \n'
    wget -O "$SOURCE_ROOT/pgprot_val_lvalue.patch" "$PATCH_URL/pgprot_val_lvalue.patch"
    patch -p1 -d "$DRIVER_SRC_DIR" < "$SOURCE_ROOT/pgprot_val_lvalue.patch"
    cmake .

    cd $SOURCE_ROOT/sysdig/build
    make
    sudo make install
    printf -- '\nSysdig build completed successfully. \n'

    # Run Tests
    runTest

    printf -- '\nInserting Sysdig kernel module. \n'
    sudo rmmod scap || true
    cd $SOURCE_ROOT/sysdig/build/driver
    sudo insmod scap.ko
    printf -- '\nInserted Sysdig kernel module successfully. \n'
}
function runTest() {
    set +e
    if [[ "$TESTS" == "true" ]]; then
    # Run tests
    #Check if directory exists
        if [ -d "$SOURCE_ROOT/sysdig" ]; then
            cd $SOURCE_ROOT/sysdig/build/
            make run-unit-test-libsinsp
        fi
    fi
    set -e
}
function enableCRB() {
    # libstdc++-static is only shipped in the CodeReady Builder repository, which is not
    # enabled by default on RHEL. Without it the dependency install fails immediately with
    # "No match for argument: libstdc++-static".
    local crb="codeready-builder-for-rhel-${VERSION_ID%%.*}-s390x-rpms"
    if sudo yum repolist 2>/dev/null | grep -q "^${crb}"; then
        printf -- 'CodeReady Builder repository is already enabled\n'
        return
    fi
    printf -- 'Enabling the CodeReady Builder repository: %s\n' "$crb"
    sudo yum config-manager --set-enabled "$crb" 2>/dev/null || true
    sudo subscription-manager repos --enable "$crb" 2>/dev/null || true
    if ! sudo yum repolist 2>/dev/null | grep -q "^${crb}"; then
        printf -- 'ERROR: unable to enable %s.\n' "$crb"
        printf -- 'It provides libstdc++-static, which is required to build Sysdig.\n'
        printf -- 'Enable the repository manually and run this script again.\n'
        exit 1
    fi
}

function enableUniverse() {
    # clang and llvm are provided by the Ubuntu 'universe' component, which is not enabled
    # on every image. Without it the dependency install fails with
    # "E: Unable to locate package llvm". Both the deb822 format used from 24.04 and the
    # classic sources.list format are handled.
    local changed=0
    local deb822="/etc/apt/sources.list.d/ubuntu.sources"
    if [ -f "$deb822" ] && ! grep -qE '^Components:.*universe' "$deb822"; then
        sudo sed -i -E 's/^(Components:.*)$/\1 universe/' "$deb822"
        changed=1
    fi
    if [ -f /etc/apt/sources.list ] && grep -qE '^deb .* main$' /etc/apt/sources.list; then
        sudo sed -i -E 's/^(deb .* main)$/\1 universe/' /etc/apt/sources.list
        changed=1
    fi
    if [ "$changed" -eq 1 ]; then
        printf -- 'Enabled the universe component, which provides clang and llvm\n'
        sudo apt-get update >/dev/null
    else
        printf -- 'The universe component is already enabled\n'
    fi
}

function installKernelDevel() {
    # The scap kernel module must be built against headers that match the running
    # kernel. Installing the kernel headers package unversioned pulls the newest one
    # in the repository, which is often not the booted kernel: that leaves
    # /lib/modules/$(uname -r)/build missing (the driver build fails) and, if the link
    # is faked up by hand, produces a module that insmod rejects on vermagic.
    if [ -d "/lib/modules/$(uname -r)/build" ]; then
        printf -- 'Kernel headers for %s are already present\n' "$(uname -r)"
        return
    fi
    printf -- 'Installing kernel headers to match running kernel %s\n' "$(uname -r)"
    case "$DISTRO" in
    rhel-*)
        sudo yum install -y "kernel-devel-$(uname -r)"
        ;;
    sles-*)
        local kver devel_ver
        kver="$(uname -r | sed 's/-default$//')"
        devel_ver=$(sudo zypper -n --no-refresh se -s --match-exact kernel-default-devel |
            awk -F'|' '{gsub(/ /,"",$4); print $4}' | grep "^${kver}\." | head -1)
        if [ -z "$devel_ver" ]; then
            printf -- 'Unable to find kernel-default-devel matching running kernel %s\n' "$(uname -r)"
            exit 1
        fi
        sudo zypper install -y --oldpackage kernel-default-devel="${devel_ver}"
        ;;
    ubuntu-*)
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "linux-headers-$(uname -r)"
        ;;
    esac
    if [ ! -d "/lib/modules/$(uname -r)/build" ]; then
        printf -- 'ERROR: /lib/modules/%s/build is still missing after installing kernel headers.\n' "$(uname -r)"
        printf -- 'The scap driver cannot be built against a mismatched kernel. Boot the kernel\n'
        printf -- 'matching the available headers, or install headers for the running kernel.\n'
        exit 1
    fi
}

function bpftoolInstall() {
    printf -- 'Installing bpftool\n' >"$LOG_FILE"
    cd "${SOURCE_ROOT}"
    git clone --recurse-submodules https://github.com/libbpf/bpftool.git
    cd bpftool && cd src
    make
    sudo make install
}

function buildContainerPlugin() {
    GO_VERSION="1.25.0"
    if [[ $(go version | awk '{print $3}' | sed 's/^go//') < "$GO_VERSION" ]]; then
        printf -- 'Installing Go\n'
        cd $SOURCE_ROOT
        wget -q https://go.dev/dl/go"${GO_VERSION}".linux-s390x.tar.gz
        chmod ugo+r go"$GO_VERSION".linux-s390x.tar.gz
        sudo tar -C /usr/local -xzf go"$GO_VERSION".linux-s390x.tar.gz
        sudo ln -sf /usr/local/go/bin/go /usr/bin/
        sudo ln -sf /usr/local/go/bin/gofmt /usr/bin/
        export GOPATH=$SOURCE_ROOT
        export PATH=$GOPATH/bin:$PATH
        export CC=$(which gcc)
        export CXX=$(which g++)
        go version
        printf -- 'Go installed successfully\n'
    fi
    printf -- '\nBuilding container plugin... \n'
    # Build container plugin
    cd $SOURCE_ROOT
    git clone --depth 1 -b plugins/container/v${PLUGINS_VERSION} https://github.com/falcosecurity/plugins.git
    cd plugins/plugins/container
    if [[ "${DISTRO}" == "sles-15.7" ]]; then
        make CC=/usr/bin/gcc-14 CXX=/usr/bin/g++-14 libcontainer.so
    else
        make libcontainer.so
    fi
    tar zcf $SOURCE_ROOT/container-${PLUGINS_VERSION}-linux-s390x.tar.gz libcontainer.so
}

function installCMakeFromSource() {
    if [[ $(cmake --version | head -n 1 | awk '{print $3}') < "3.28.0" ]]; then
        sudo apt-get remove --purge -y cmake || true
        sudo yum remove -y cmake || true

        printf -- '\nInstalling CMake (3.28.3) from source...\n'
        cd $SOURCE_ROOT
        wget -q https://cmake.org/files/v3.28/cmake-3.28.3.tar.gz
        tar -xf cmake-3.28.3.tar.gz
        cd cmake-3.28.3
        ./bootstrap
        make -j"$(nproc)"
        sudo make install
        hash -r
        cmake --version
        rm $SOURCE_ROOT/cmake-3.28.3.tar.gz
        printf -- '\nCMake 3.28.3 installed successfully.\n'
    fi
}

function logDetails() {
    printf -- 'SYSTEM DETAILS\n' >"$LOG_FILE"
    if [ -f "/etc/os-release" ]; then
        cat "/etc/os-release" >>"$LOG_FILE"
    fi
    cat /proc/version >>"$LOG_FILE"
    printf -- "\nDetected %s \n" "$PRETTY_NAME"
    printf -- "Request details : PACKAGE NAME= %s , VERSION= %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" | tee -a "$LOG_FILE"
}

# Print the usage message
function printHelp() {
    echo
    echo "Usage: "
    echo "  bash build_sysdig.sh  [-d debug] [-y install-without-confirmation] [-t install-with-tests]"
    echo
}

while getopts "h?dyt" opt; do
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
        if command -v "$PACKAGE_NAME" >/dev/null; then
            printf -- "%s is detected with version %s .\n" "$PACKAGE_NAME" "$PACKAGE_VERSION" | tee -a "$LOG_FILE"
            TESTS="true"
            runTest
            exit 0
        else
            TESTS="true"
        fi
        ;;
    esac
done
function printSummary() {
    printf -- '\n********************************************************************************************************\n'
    printf -- "\n* Getting Started * \n"
    printf -- '\nRun sysdig --help to see all available options to run sysdig\n'
    printf -- "\nRun sysdig: \n"
    printf -- "    sysdig --version \n\n"
    printf -- "    sudo /usr/local/bin/sysdig \n\n"
    printf -- "    sudo /usr/local/bin/csysdig \n\n"
    printf -- '\nFor more information on sysdig, please visit https://docs.sysdig.com/?lang=en \n\n'
    printf -- '**********************************************************************************************************\n'
}
logDetails
prepare

case "$DISTRO" in
"rhel-8.10")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    enableCRB |& tee -a "$LOG_FILE"
    sudo yum install -y wget tar patch gcc gcc-c++ git bpftool clang pkg-config elfutils-libelf-devel kernel-devel kmod llvm perl libstdc++-static |& tee -a "$LOG_FILE"
    installKernelDevel |& tee -a "$LOG_FILE"
    installCMakeFromSource |& tee -a "$LOG_FILE"
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;
"rhel-9.6" | "rhel-9.8")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    enableCRB |& tee -a "$LOG_FILE"
    sudo yum install -y wget tar patch gcc gcc-c++ git clang-19.1.7 llvm-19.1.7 pkg-config elfutils-libelf-devel kernel-devel kmod perl libstdc++-static |& tee -a "$LOG_FILE"
    installKernelDevel |& tee -a "$LOG_FILE"
    installCMakeFromSource |& tee -a "$LOG_FILE"
    bpftoolInstall |& tee -a "$LOG_FILE" 
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;
"rhel-10.0" | "rhel-10.2")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    enableCRB |& tee -a "$LOG_FILE"
    sudo yum install -y wget tar patch gcc gcc-c++ git bpftool clang cmake pkg-config elfutils-libelf-devel kernel-devel kmod llvm perl libstdc++-static |& tee -a "$LOG_FILE"
    installKernelDevel |& tee -a "$LOG_FILE"
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;
"sles-15.7")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    # clang19/llvm19 replace the unversioned clang/llvm packages, which on SLES 15 SP7
    # resolve to 7.0.1 - too old to compile the modern BPF probe (needs >= 12). They
    # cannot be installed side by side: clang19 and clang7 both own /usr/bin/clang-cpp.
    sudo zypper install -y \
        curl wget tar patch git \
        gcc gcc-c++ gcc14 gcc14-c++ \
        zlib-devel libelf-devel pkg-config kmod \
        openssl-devel \
        cmake clang19 llvm19 bpftool |& tee -a "$LOG_FILE"
    installKernelDevel |& tee -a "$LOG_FILE"
    # Configure GCC alternatives. The scap kernel module is built by Kbuild, which uses
    # the default 'gcc'. That must stay at gcc-7, the compiler the SLES 15 SP7 kernel was
    # built with: a newer gcc emits __fentry__ references the kernel does not export and
    # modpost fails with "__fentry__ undefined". gcc-14 is used for the rest of the build
    # via CMAKE_C_COMPILER/CMAKE_CXX_COMPILER.
    sudo update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-7 70
    sudo update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-7 70
    sudo update-alternatives --set gcc /usr/bin/gcc-7
    sudo update-alternatives --set g++ /usr/bin/g++-7
    gcc -v |& tee -a "$LOG_FILE"
    configureAndInstall | tee -a "$LOG_FILE"
    ;;
"sles-16.0")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    # SLES 16 provides gcc 15 and cmake 3.31 as the defaults, so no alternatives are needed.
    # ncurses-devel is required because the bundled ncurses is not usable here, see the
    # cmake invocation in configureAndInstall(). Note the SLES 16 package names differ from
    # SLES 15: libopenssl-devel and pkgconf-pkg-config.
    sudo zypper install -y \
        curl wget tar patch git make perl \
        gcc gcc-c++ \
        zlib-devel libelf-devel ncurses-devel pkgconf-pkg-config kmod \
        libopenssl-devel \
        cmake bpftool |& tee -a "$LOG_FILE"
    # No clang package is installed here: SUSE does not provide clang for SLES 16 on
    # s390x, so the modern BPF probe is not built. See configureAndInstall().
    installKernelDevel |& tee -a "$LOG_FILE"
    gcc -v |& tee -a "$LOG_FILE"
    configureAndInstall | tee -a "$LOG_FILE"
    ;;
"ubuntu-22.04" | "ubuntu-24.04")
    printf -- "Installing %s %s for %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" | tee -a "$LOG_FILE"
    printf -- '\nInstalling dependencies \n' | tee -a "$LOG_FILE"
    sudo apt-get update >/dev/null
    export DEBIAN_FRONTEND=noninteractive
    enableUniverse |& tee -a "$LOG_FILE"
    sudo apt update && sudo DEBIAN_FRONTEND=noninteractive apt-get install -y curl wget tar patch git g++ gcc zlib1g clang llvm linux-headers-generic cmake libelf-dev pkg-config kmod libssl-dev |& tee -a "$LOG_FILE"
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y  g++-11
    installKernelDevel |& tee -a "$LOG_FILE"
    sudo update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-11 11
    sudo update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-11 11
    gcc -v
    if [[ "${DISTRO}" == "ubuntu-22.04" ]]; then
        installCMakeFromSource |& tee -a "$LOG_FILE"
    fi
    bpftoolInstall |& tee -a "$LOG_FILE" 
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;
*)
    printf -- "%s not supported \n" "$DISTRO" | tee -a "$LOG_FILE"
    exit 1
    ;;
esac
printSummary | tee -a "$LOG_FILE"

