#!/bin/bash
# © Copyright IBM Corporation 2026.
# LICENSE: Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0)
#
# Instructions:
# Download build script: wget https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Couchbase/8.0.3/build_couchbase.sh
# Execute build script: bash build_couchbase.sh  (provide -h for help)
#

set -ex -o pipefail

PACKAGE_NAME="couchbase"
PACKAGE_VERSION="8.0.3"
DATE_AND_TIME="$(date +"%F-%T")"
SOURCE_ROOT=$(pwd)
LOG_FILE="$SOURCE_ROOT/${PACKAGE_NAME}-${PACKAGE_VERSION}-${DATE_AND_TIME}.log"
PATCH_URL="https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Couchbase/8.0.3/patch"

TESTS="false"
HAS_PREFIX="false"
CB_PREFIX="$SOURCE_ROOT/couchbase/install"

if [ -f "/etc/os-release" ]; then
  source "/etc/os-release"
else
  printf -- "/etc/os-release file not found. Platform is not supported.\n"
  exit 1
fi

DISTRO=$(echo $(echo $ID | sed 's/sles/suse/g')$VERSION_ID | sed -E -e 's/(rhel[[:digit:]]|suse[[:digit:]]{2}).*/\1/g')

PRESERVE_ENVARS=~/.bash_profile

CACHE_DIRECTORY=~/.cbdepscache

mkdir -p $SOURCE_ROOT/patch
mkdir -p $CACHE_DIRECTORY

function prepareRHEL8() {
    source $PRESERVE_ENVARS
    printf -- "Installing dependencies from repository.\n"
    #sudo subscription-manager repos --enable codeready-builder-for-rhel-8-s390x-rpms
    #sudo subscription-manager repos --enable rhel-8-for-s390x-appstream-rpms
    sudo dnf install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-8.noarch.rpm
    sudo yum install -y gcc-toolset-13 gcc-toolset-13-gcc gcc-toolset-13-gcc-c++ gcc-toolset-13-libatomic-devel gcc-toolset-13-libstdc++-devel
    sudo ln -sf /opt/rh/gcc-toolset-13/root/usr/bin/gcc /usr/local/bin/gcc
    sudo ln -sf /opt/rh/gcc-toolset-13/root/usr/bin/g++ /usr/local/bin/g++
    sudo yum install -y atk-devel autoconf automake binutils-devel bison bzip2 ccache \
        cmake cups-devel flex git gnome-keyring libcurl-devel langpacks-en glibc-all-langpacks \
        libev-devel libtool make ncurses-devel ninja-build openssl-devel perl openssl-perl libpsl-devel\
        python2 python38 python38-devel python38-pip python3-httplib2 tar texinfo unzip wget which xz xz-devel \
        glib2-devel clang diffutils procps asciidoctor jq patch

    sudo ln -sf /usr/bin/python3 /usr/bin/python
    sudo alternatives --set python /usr/bin/python3.8
    sudo alternatives --set python3 /usr/bin/python3.8
    python --version
    python3 --version

    sudo ln -sf /opt/rh/gcc-toolset-13/root/usr/bin/as /usr/bin/as
    pip3 install httplib2 --user
    echo 'export CC=/opt/rh/gcc-toolset-13/root/usr/bin/gcc' >> $PRESERVE_ENVARS
    echo 'export CXX=/opt/rh/gcc-toolset-13/root/usr/bin/g++' >> $PRESERVE_ENVARS
    echo "export PATH=/opt/rh/gcc-toolset-13/root/usr/bin:$PATH" >> $PRESERVE_ENVARS
    echo "export LANG=en_US.UTF-8" >> $PRESERVE_ENVARS
}

function prepareRHEL9() {
    printf -- "Installing dependencies from repository.\n"
    #sudo subscription-manager repos --enable codeready-builder-for-rhel-9-s390x-rpms
    #sudo subscription-manager repos --enable rhel-9-for-s390x-appstream-rpms
    sudo dnf install -y https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm
    sudo yum install -y gcc-toolset-13 gcc-toolset-13-gcc gcc-toolset-13-gcc-c++ gcc-toolset-13-libatomic-devel gcc-toolset-13-libstdc++-devel
    source /opt/rh/gcc-toolset-13/enable
    sudo yum install -y atk-devel autoconf automake binutils-devel bison bzip2 perl \
        cmake cups-devel flex git gnome-keyring libcurl-devel langpacks-en glibc-all-langpacks ccache \
        libtool make ncurses-devel ninja-build openssl-devel openssl-perl perl-core libpsl-devel lz4 lz4-devel \
        python3 python3-devel tar texinfo unzip wget which xz xz-devel glib2-devel clang compat-openssl11 python3-httplib2 asciidoctor jq patch

    sudo ln -sf /usr/bin/python3 /usr/bin/python
    sudo ln -sf /usr/bin/gcc /usr/bin/s390x-linux-gnu-gcc
    sudo ldconfig

    echo 'export CC=/opt/rh/gcc-toolset-13/root/usr/bin/gcc' >> $PRESERVE_ENVARS
    echo 'export CXX=/opt/rh/gcc-toolset-13/root/usr/bin/g++' >> $PRESERVE_ENVARS
    echo 'export PATH=/opt/rh/gcc-toolset-13/root/usr/bin:$PATH' >> $PRESERVE_ENVARS
}
function buildPython311() {
    sudo zypper install -y gcc make tar xz zlib-devel libffi-devel libopenssl-devel readline-devel sqlite3-devel xz-devel libbz2-devel
    cd $SOURCE_ROOT
    wget https://www.python.org/ftp/python/3.11.9/Python-3.11.9.tgz
    tar -xf "Python-3.11.9.tgz"
    cd "Python-3.11.9"
    ./configure --enable-optimizations --with-ensurepip=install
    make -j4
    sudo make altinstall
}
function prepareSUSE15() {
    sudo zypper install -y asciidoc autoconf automake cmake curl libcurl-devel flex openssh \
        gcc gcc-c++ gcc14-c++ gcc14 git-core glib2 glib2-devel \
        libopenssl-devel libncurses6 xz glibc-locale bzip2 ccache\
        libexpat1 libexpat-devel libtirpc-devel libtool libxml2-tools libxslt-tools binutils-devel\
        make makedepend ncurses-devel ninja patch pkg-config libpsl-devel\
        python3 python-xml python3-httplib2 re2c ruby sqlite3 tar \
        unixODBC wget which  xmlto python3-pip python3-devel jq

    buildPython311
    sudo ln -sf /usr/local/bin/python3.11 /usr/bin/python3
    sudo ln -sf /usr/bin/python3 /usr/bin/python
    pip3 install pyparsing
    pip3 install httplib2 --user
    python3 -m pip install "httplib2<0.30.0" --user
    export SSL_CERT_FILE=/etc/ssl/ca-bundle.pem
    sudo update-alternatives --install /usr/bin/cc cc /usr/bin/gcc-14 14
    sudo update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-14 14
    sudo update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-14 14
    sudo update-alternatives --install /usr/bin/c++ c++ /usr/bin/g++-14 14
    sudo ln -sf /usr/bin/gcc /usr/bin/s390x-linux-gnu-gcc

    echo 'export CC=/usr/bin/gcc' >> $PRESERVE_ENVARS
    echo 'export CXX=/usr/bin/g++' >> $PRESERVE_ENVARS
    echo "export LANG=en_US.UTF-8" >> $PRESERVE_ENVARS
}

function prepareUB22() {
    printf -- "Installing dependencies from repository.\n"
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive TZ=America/Toronto apt-get install -y \
        autoconf automake autotools-dev binutils-dev bison ccache cmake curl flex  \
        git libssl-dev libcurl4-openssl-dev ncurses-dev ninja-build python3.10 locales locales-all libpsl-dev \
        python3-httplib2 python3-six pkg-config re2c texinfo tzdata unzip wget libglib2.0-dev libtool software-properties-common
        sudo add-apt-repository -y ppa:ubuntu-toolchain-r/test
        sudo apt-get install -y g++-13 gcc-13 gcc-13-multilib g++-13-multilib jq

    sudo ln -sf /usr/bin/python3 /usr/bin/python
    echo "export LANG=en_US.UTF-8" >> $PRESERVE_ENVARS
    echo "export CC=gcc" >> $PRESERVE_ENVARS
    echo "export CXX=g++" >> $PRESERVE_ENVARS

    sudo update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-13 13
    sudo update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-13 13
}

function prepareUB24() {
    printf -- "Installing dependencies from repository.\n"
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive TZ=America/Toronto apt-get install -y \
        autoconf automake autotools-dev binutils-dev bison ccache cmake curl flex bzip2 \
        git libssl-dev libcurl4-openssl-dev ncurses-dev ninja-build python3 locales locales-all libpsl-dev \
        python3-httplib2 python3-six pkg-config re2c texinfo tzdata unzip wget xz-utils \
        g++-13 gcc-13 gcc-13-multilib g++-13-multilib libglib2.0-dev libtool tar unzip software-properties-common jq
    sudo add-apt-repository -y ppa:deadsnakes/ppa 
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive TZ=America/Toronto apt-get install -y python3.11 python3.11-venv python3.11-dev
    sudo update-alternatives --install /usr/bin/python3 python3 /usr/bin/python3.11 1
    sudo ln -sf /usr/bin/python3 /usr/bin/python
    echo "export LANG=en_US.UTF-8" >> $PRESERVE_ENVARS
    echo "export CC=gcc" >> $PRESERVE_ENVARS
    echo "export CXX=g++" >> $PRESERVE_ENVARS

    sudo update-alternatives --install /usr/bin/gcc gcc /usr/bin/gcc-13 13
    sudo update-alternatives --install /usr/bin/g++ g++ /usr/bin/g++-13 13
}


function installGo() {
    source $PRESERVE_ENVARS || true
    printf -- "Start building golang.\n"
    if command -v "go" >/dev/null; then
        printf -- "Golang already exists.\n"
        return 0
    fi

    cd $SOURCE_ROOT
    wget https://go.dev/dl/go1.26.3.linux-s390x.tar.gz --no-check-certificate
    chmod ugo+r go1.26.3.linux-s390x.tar.gz
    sudo tar -C /usr/local -xzf go1.26.3.linux-s390x.tar.gz
    #export GOROOT=/usr/local/go
    echo "export PATH=/usr/local/go/bin:$PATH" >> $PRESERVE_ENVARS
    export PATH=/usr/local/go/bin:$PATH
    echo "export GOPATH=$(go env GOPATH)" >> $PRESERVE_ENVARS
    go version
    cp go1.26.3.linux-s390x.tar.gz $CACHE_DIRECTORY

    printf -- "Finished building golang.\n"
}

function installCmake() {
    source $PRESERVE_ENVARS
    printf -- "Start building CMake.\n"
    if command -v "cmake" >/dev/null; then
    CMAKE_VERSION=($(cmake --version))
        if [ ${CMAKE_VERSION[2]} == 3.27.4 ]; then
            printf -- "Cmake already exists.\n"
            return 0
        fi
    fi

    cd $SOURCE_ROOT
    rm -rdf cmake-3.27.4
    wget https://cmake.org/files/v3.27/cmake-3.27.4.tar.gz
    tar -xzf cmake-3.27.4.tar.gz
    cd cmake-3.27.4
    ./bootstrap --prefix=/usr
    make -j$(nproc)
    sudo make install
    hash -r

    printf -- "Finished building CMake.\n"
}

function installRepoTool() {
    source $PRESERVE_ENVARS
    printf -- "Start getting repo .\n"
    if [ -f  /usr/bin/repo ]; then
        printf -- "Repo already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    curl https://storage.googleapis.com/git-repo-downloads/repo >repo
    chmod a+x repo
    sudo mv repo /usr/bin

    printf -- "Finished getting repo .\n"
}

function installGflags() {
    source $PRESERVE_ENVARS
    NAME_GFLAGS=gflags
    VERSION_GFLAGS=2.2.2
    BUILD_GFLAGS=1
    PACKAGE_GFLAGS=$NAME_GFLAGS-linux-s390x-$VERSION_GFLAGS-$BUILD_GFLAGS

    # Guard Clause: Skip if exists in cache
    if [ -f "$CACHE_DIRECTORY/$PACKAGE_GFLAGS.tgz" ]; then
        printf -- "Package %s already exists. Skipping build.\n" "$PACKAGE_GFLAGS"
        return 0
    fi

    printf -- "Start building %s .\n" "$PACKAGE_GFLAGS"
    cd "$SOURCE_ROOT"
    
    # Check if directory exists, otherwise download and extract
    if [ ! -d "gflags-$VERSION_GFLAGS" ]; then
        wget https://github.com/gflags/gflags/archive/refs/tags/v$VERSION_GFLAGS.tar.gz
        tar xzf v$VERSION_GFLAGS.tar.gz
    else
        printf -- "gflags source directory already exists, skipping download\n"
    fi
    
    cd "gflags-$VERSION_GFLAGS"
    
    # Clean and create build directory
    rm -rf build
    mkdir -p build && cd build
    cmake .. \
        -D CMAKE_BUILD_TYPE=Release \
        -D BUILD_SHARED_LIBS=OFF \
        -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D BUILD_STATIC_LIBS=ON \
        -D INSTALL_STATIC_LIBS=ON \
        -D CMAKE_INSTALL_LIBDIR=lib \
        -D CMAKE_POSITION_INDEPENDENT_CODE=ON
    make -j$(nproc)
    sudo make install  

    cd _build
    # Couchbase needs this CMake helper to find the headers and libs
    sudo tee CMakeLists.txt <<EOF > /dev/null
FILE (COPY include DESTINATION "\${CMAKE_INSTALL_PREFIX}")
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF

    # Standard packaging for s390x cache using GNU format
    sudo tar --format=gnu --owner=0 --group=0 -czvf "$PACKAGE_GFLAGS.tgz" ./*
    sudo md5sum "$PACKAGE_GFLAGS.tgz" | cut -d' ' -f1 | sudo tee "$PACKAGE_GFLAGS.md5" > /dev/null
    
    # Copy both tgz and md5 to the cache directory
    sudo cp "$PACKAGE_GFLAGS.tgz" "$PACKAGE_GFLAGS.md5" "$CACHE_DIRECTORY"

    printf -- "Finished building %s .\n" "$PACKAGE_GFLAGS" 

    printf -- "Finished building gflags .\n"
}

function buildBenchmark() {
    source $PRESERVE_ENVARS
    NAME_BENCHMARK=benchmark
    VERSION_BENCHMARK=v1.9.1
    BUILD_BENCHMARK=cb1
    PACKAGE_BENCHMARK=$NAME_BENCHMARK-linux-s390x-$VERSION_BENCHMARK-$BUILD_BENCHMARK

    printf -- "Start building %s .\n" "$PACKAGE_BENCHMARK"
    if [ -d  $SOURCE_ROOT/$NAME_BENCHMARK ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b $VERSION_BENCHMARK --depth 1 https://github.com/couchbasedeps/benchmark.git
    cd benchmark
    cmake -D CMAKE_INSTALL_PREFIX=$(pwd)/_build -D CMAKE_BUILD_TYPE=RelWithDebInfo -D CMAKE_INSTALL_LIBDIR=lib -D CMAKE_CXX_STANDARD=17 -D CMAKE_CXX_STANDARD_REQUIRED=ON -D BUILD_SHARED_LIBS=OFF -D BENCHMARK_ENABLE_TESTING=OFF -D BENCHMARK_ENABLE_GTEST_TESTS=OFF -D BENCHMARK_ENABLE_INSTALL=ON -D BENCHMARK_DOWNLOAD_DEPENDENCIES=OFF
    cmake --build . --target install
    cmake -E remove_directory ./_build/lib/pkgconfig
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_BENCHMARK.tgz *
    MD5_BENCHMARK=($(md5sum $PACKAGE_BENCHMARK.tgz))
    echo $MD5_BENCHMARK > $PACKAGE_BENCHMARK.md5
    # Copy the package to destination
    cp $PACKAGE_BENCHMARK.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_BENCHMARK"
}

function buildBoost() {
    source $PRESERVE_ENVARS
    NAME_BOOST=boost
    VERSION_BOOST=1.86.0
    BUILD_BOOST=cb3
    PACKAGE_BOOST=$NAME_BOOST-linux-s390x-$VERSION_BOOST-$BUILD_BOOST

    printf -- "Start building %s .\n" "$PACKAGE_BOOST"
    if [ -d  $SOURCE_ROOT/boost-1.86.0 ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    sudo ldconfig /usr/local/lib64 /usr/local/lib
    cd $SOURCE_ROOT
    TOOLSET=gcc
    URL=https://github.com/boostorg/boost/releases/download/boost-$VERSION_BOOST/boost-$VERSION_BOOST-cmake.tar.gz
    curl -sSL $URL |tar xzf -
    cd boost-1.86.0
    ./bootstrap.sh --with-libraries=context,chrono,date_time,filesystem,program_options,regex,system,thread --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    options=(toolset=$TOOLSET variant=release link=static runtime-link=shared threading=multi --without-python address-model=64 cflags=-fno-omit-frame-pointer cxxflags=-fno-omit-frame-pointer cxxflags=-fPIC cxxflags=-std=c++17)
    ./b2 -j 4 ${options[@]} install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_BOOST.tgz *
    MD5_BOOST=($(md5sum $PACKAGE_BOOST.tgz))
    echo $MD5_BOOST >$PACKAGE_BOOST.md5
    # Copy the package to destination
    cp $PACKAGE_BOOST.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_BOOST"
}

function buildCbpy() {
    source $PRESERVE_ENVARS
    NAME_CBPY=cbpy
    VERSION_CBPY=3.14.2
    BUILD_CBPY=4
    PACKAGE_CBPY=$NAME_CBPY-linux-s390x-$VERSION_CBPY-$BUILD_CBPY

    printf -- "Start building %s .\n" "$PACKAGE_CBPY"
    if [ -d  $SOURCE_ROOT/$NAME_CBPY ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    source $HOME/.cargo/env

    cd $SOURCE_ROOT
    wget https://repo.anaconda.com/miniconda/Miniconda3-py311_23.5.0-3-Linux-s390x.sh
    chmod a+x Miniconda3-py311_23.5.0-3-Linux-s390x.sh

    ./Miniconda3-py311_23.5.0-3-Linux-s390x.sh -b -p ./cbpy
    cd cbpy
    ./bin/pip3 install msgpack-python
    ./bin/pip3 install natsort
    ./bin/pip3 install pem
    ./bin/pip3 install pycryptodome
    ./bin/pip3 install python-snappy
    ./bin/pip3 install requests
    ./bin/pip3 install cryptography==38.0.4
    # Packaging build files
    tar -czvf $PACKAGE_CBPY.tgz bin lib share ssl
    MD5_CBPY=($(md5sum $PACKAGE_CBPY.tgz))
    echo $MD5_CBPY >$PACKAGE_CBPY.md5
    # Copy the package to destination
    cp $PACKAGE_CBPY.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_CBPY"
}

function buildCurl() {
    source $PRESERVE_ENVARS
    NAME_CURL=curl
    VERSION_CURL=8.21.0
    BUILD_CURL=2
    PACKAGE_CURL=$NAME_CURL-linux-s390x-$VERSION_CURL-$BUILD_CURL

    printf -- "Start building %s .\n" "$PACKAGE_CURL"
    if [ -d  $SOURCE_ROOT/$NAME_CURL ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    sudo ldconfig /usr/local/lib64 /usr/local/lib
    git clone -b curl-8_9_1 --depth 1 https://github.com/curl/curl.git
    cd curl
    cmake -G "Unix Makefiles" .
    autoreconf -fi
    ./configure --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib --without-ssl
    make -j$(nproc)
    make install
    hash -r
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY bin lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    echo "$VERSION_CURL-$BUILD_CURL" >VERSION.txt
    # Packaging build files
    tar -czvf $PACKAGE_CURL.tgz *
    MD5_CURL=($(md5sum $PACKAGE_CURL.tgz))
    echo $MD5_CURL >$PACKAGE_CURL.md5
    # Copy the package to destination
    cp $PACKAGE_CURL.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_CURL"
}

function buildDconvertion() {
    source $PRESERVE_ENVARS
    NAME_DCONVERTION=double-conversion
    VERSION_DCONVERTION=3.3.0
    BUILD_DCONVERTION=cb1
    PACKAGE_DCONVERTION=$NAME_DCONVERTION-linux-s390x-$VERSION_DCONVERTION-$BUILD_DCONVERTION

    printf -- "Start building %s .\n" "$PACKAGE_DCONVERTION"
    if [ -d  $SOURCE_ROOT/$NAME_DCONVERTION ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b v$VERSION_DCONVERTION --depth 1 https://github.com/google/double-conversion.git
    cd double-conversion
    cmake -D BUILD_SHARED_LIBS=OFF -D BUILD_TESTING=OFF -D CMAKE_INSTALL_PREFIX=$(pwd)/_build -D CMAKE_INSTALL_LIBDIR=lib .
    make -j$(nproc)
    make install
    cmake -E remove_directory $(pwd)/_build/lib/cmake
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_DCONVERTION.tgz *
    MD5_DCONVERTION=($(md5sum $PACKAGE_DCONVERTION.tgz))
    echo $MD5_DCONVERTION >$PACKAGE_DCONVERTION.md5
    # Copy the package to destination
    cp $PACKAGE_DCONVERTION.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_DCONVERTION"
}

function buildErlang() {
    source $PRESERVE_ENVARS
    NAME_ERLANG=erlang
    VERSION_ERLANG=28.5.0.5
    BUILD_ERLANG=1
    PACKAGE_ERLANG=$NAME_ERLANG-linux-s390x-$VERSION_ERLANG-$BUILD_ERLANG

    printf -- "Start building %s .\n" "$PACKAGE_ERLANG"
    if [ -d  $SOURCE_ROOT/$NAME_ERLANG ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b couchbase-$VERSION_ERLANG --depth 1 https://github.com/couchbasedeps/erlang.git
    cd erlang
    ./configure --prefix=$(pwd)/_build \
            --libdir=$(pwd)/_build/lib \
            --enable-smp-support \
            --disable-hipe \
            --disable-fp-exceptions \
            --without-javac \
            --enable-m64-build \
            CFLAGS="-fno-strict-aliasing -O3 -ggdb3"
    make -j$(nproc)
    make install
    hash -r
    cd _build
    echo $VERSION_ERLANG >VERSION.txt
    cat <<EOF >CMakeLists.txt
FILE (COPY bin lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EXECUTE_PROCESS (
    COMMAND "\${CMAKE_INSTALL_PREFIX}/lib/erlang/Install"
        -minimal "\${CMAKE_INSTALL_PREFIX}/lib/erlang"
)
EOF
    # Packaging build files
    tar -czvf $PACKAGE_ERLANG.tgz *
    MD5_ERLANG=($(md5sum $PACKAGE_ERLANG.tgz))
    echo $MD5_ERLANG >$PACKAGE_ERLANG.md5
    # Copy the package to destination
    cp $PACKAGE_ERLANG.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_ERLANG"
    printf -- "Start building %s .\n" "rebar3 3.25.1"
    cd $SOURCE_ROOT
    VERSION_REBAR3=3.25.1
    PATH=$PATH:$SOURCE_ROOT/erlang/bin
    git clone -b $VERSION_REBAR3  --depth 1 https://github.com/erlang/rebar3
    cd rebar3
    ./bootstrap
    sudo cp rebar3 /usr/local/bin/
    printf -- "Finished building %s .\n" "rebar3 3.25.1"
}

function buildFbuf() {
    source $PRESERVE_ENVARS
    NAME_FBUF=flatbuffers
    VERSION_FBUF=v1.10.0
    BUILD_FBUF=cb7
    PACKAGE_FBUF=$NAME_FBUF-linux-s390x-$VERSION_FBUF-$BUILD_FBUF

    printf -- "Start building %s .\n" "$PACKAGE_FBUF"
    if [ -d  $SOURCE_ROOT/$NAME_FBUF ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b $VERSION_FBUF --depth 1 https://github.com/google/flatbuffers
    cd flatbuffers
    wget $PATCH_URL/flatbuffers.diff -P $SOURCE_ROOT/patch
    git apply $SOURCE_ROOT/patch/flatbuffers.diff
    curl https://github.com/google/flatbuffers/commit/2e865f4d4e67a9b628c137aab7da8140dd9339a4.patch | git apply -
    cmake -G "Unix Makefiles" -D CMAKE_INSTALL_PREFIX=$(pwd)/_build -D CMAKE_BUILD_TYPE=Release -D FLATBUFFERS_BUILD_TESTS=OFF -D CMAKE_INSTALL_LIBDIR=lib -DFLATBUFFERS_WERROR=OFF  -DCMAKE_CXX_FLAGS="-Wno-error -Wno-stringop-overread -Wno-stringop-overflow -Wno-array-bounds"
    make -j $(nproc)
    make install
    hash -r
    cd _build
    touch CMakeLists.txt
    # Packaging build files
    tar -czvf $PACKAGE_FBUF.tgz *
    MD5_FBUF=($(md5sum $PACKAGE_FBUF.tgz))
    echo $MD5_FBUF >$PACKAGE_FBUF.md5
    # Copy the package to destination
    cp $PACKAGE_FBUF.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_FBUF"
}

function buildFmt() {
    source $PRESERVE_ENVARS
    NAME_FMT=fmt
    VERSION_FMT=11.0.0
    BUILD_FMT=cb2
    PACKAGE_FMT=$NAME_FMT-linux-s390x-$VERSION_FMT-$BUILD_FMT

    printf -- "Start building %s .\n" "$PACKAGE_FMT"
    if [ -d  $SOURCE_ROOT/$NAME_FMT ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b $VERSION_FMT --depth 1 https://github.com/fmtlib/fmt.git
    cd fmt
    cmake -D CMAKE_INSTALL_PREFIX=$(pwd)/_build -D CMAKE_BUILD_TYPE=RelWithDebInfo -D CMAKE_CXX_VISIBILITY_PRESET=hidden -D CMAKE_POSITION_INDEPENDENT_CODE=ON -D CMAKE_INSTALL_LIBDIR=lib .
    make -j$(nproc)
    make install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_FMT.tgz *
    MD5_FMT=($(md5sum $PACKAGE_FMT.tgz))
    echo $MD5_FMT >$PACKAGE_FMT.md5
    # Copy the package to destination
    cp $PACKAGE_FMT.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_FMT"
}

function buildSnappy() {
    source $PRESERVE_ENVARS
    NAME_SNAPPY=snappy
    VERSION_SNAPPY=1.1.10
    BUILD_SNAPPY=cb3
    PACKAGE_SNAPPY=$NAME_SNAPPY-linux-s390x-$VERSION_SNAPPY-$BUILD_SNAPPY

    printf -- "Start building %s .\n" "$PACKAGE_SNAPPY"
    if [ -d  $SOURCE_ROOT/snappy ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b $VERSION_SNAPPY --depth 1 https://github.com/google/snappy.git
    cd snappy
    wget https://raw.githubusercontent.com/couchbase/tlm/8.0.0/deps/packages/snappy/snappy.patch
    git apply snappy.patch
    cmake -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D SNAPPY_BUILD_TESTS=OFF \
        -D BUILD_SHARED_LIBS=ON \
        -D CMAKE_INSTALL_LIBDIR=lib \
        -D SNAPPY_BUILD_BENCHMARKS=OFF .
    make -j$(nproc)
    make install
    hash -r
    cd _build
    cat <<EOF >CMakeLists.txt
file(GLOB snappy_libs lib/*snappy*)
file(COPY \${snappy_libs} DESTINATION "\${CMAKE_INSTALL_PREFIX}/lib")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_SNAPPY.tgz *
    MD5_SNAPPY=($(md5sum $PACKAGE_SNAPPY.tgz))
    echo $MD5_SNAPPY >$PACKAGE_SNAPPY.md5
    # Copy the package to destination
    cp $PACKAGE_SNAPPY.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_SNAPPY"
}

function buildOssl() {
    source $PRESERVE_ENVARS
    NAME_OSSL=openssl
    VERSION_OSSL=3.5.7
    BUILD_OSSL=1
    PACKAGE_OSSL=$NAME_OSSL-linux-s390x-$VERSION_OSSL-$BUILD_OSSL

    printf -- "Start building %s .\n" "$PACKAGE_OSSL"
    if [ -d  $SOURCE_ROOT/$NAME_OSSL-$VERSION_OSSL ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    wget https://github.com/openssl/openssl/releases/download/openssl-$VERSION_OSSL/openssl-$VERSION_OSSL.tar.gz
    tar -xzf openssl-$VERSION_OSSL.tar.gz
    cd openssl-$VERSION_OSSL

    ./config --prefix=$(pwd)/_build --openssldir=$(pwd)/_build/etc/openssl --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    hash -r
    cd _build
    echo "$VERSION_OSSL-$BUILD_OSSL" >VERSION.txt
    cat <<EOF >CMakeLists.txt
FILE (COPY bin DESTINATION "\${CMAKE_INSTALL_PREFIX}")
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
FILE (COPY etc DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_OSSL.tgz *
    MD5_OSSL=($(md5sum $PACKAGE_OSSL.tgz))
    echo $MD5_OSSL >$PACKAGE_OSSL.md5
    # Copy the package to destination
    cp $PACKAGE_OSSL.* $CACHE_DIRECTORY
    printf -- "Finished building %s .\n" "$PACKAGE_OSSL"
}

function buildLibevent() {
    source $PRESERVE_ENVARS
    NAME_LIBEVENT=libevent
    VERSION_LIBEVENT=2.1.13
    BUILD_LIBEVENT=cb2
    PACKAGE_LIBEVENT=$NAME_LIBEVENT-linux-s390x-$VERSION_LIBEVENT-$BUILD_LIBEVENT

    printf -- "Start building %s .\n" "$PACKAGE_LIBEVENT"
    if [ -d  $SOURCE_ROOT/$NAME_LIBEVENT ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    OPENSSL_BUILD=$SOURCE_ROOT/openssl-3.5.7/_build

    cd $SOURCE_ROOT
    git clone -b release-$VERSION_LIBEVENT-stable --depth 1 https://github.com/libevent/libevent.git
    cd libevent

    cmake -D CMAKE_INSTALL_PREFIX=`pwd`/_build \
        -D CMAKE_INSTALL_LIBDIR=lib \
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D EVENT__DISABLE_BENCHMARK=ON \
        -D EVENT__DISABLE_REGRESS=ON \
        -D EVENT__DISABLE_SAMPLES=ON \
        -D OPENSSL_ROOT_DIR=$OPENSSL_BUILD .

    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION \${CMAKE_INSTALL_PREFIX})
EOF
    # Packaging build files
    tar -czvf $PACKAGE_LIBEVENT.tgz *
    MD5_LIBEVENT=($(md5sum $PACKAGE_LIBEVENT.tgz))
    echo $MD5_LIBEVENT >$PACKAGE_LIBEVENT.md5
    # Copy the package to destination
    cp $PACKAGE_LIBEVENT.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_LIBEVENT"
}

function buildGlog() {
    source $PRESERVE_ENVARS
    NAME_GLOG=glog
    VERSION_GLOG=v0.4.0
    BUILD_GLOG=cb3
    PACKAGE_GLOG=$NAME_GLOG-linux-s390x-$VERSION_GLOG-$BUILD_GLOG
    
    printf -- "Start building %s .\n" "$PACKAGE_GLOG"
    if [ -d  $SOURCE_ROOT/$NAME_GLOG ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi
    
    
    cd $SOURCE_ROOT
    git clone -b $VERSION_GLOG --depth 1 https://github.com/google/glog.git
    cd glog 
     # 2. Path to the fixed gflags (required for symbol registration)
    GFLAGS_DIR="$SOURCE_ROOT/couchbase/build/tlm/deps/gflags.exploded"
    
    # 3. Build with explicit gflags support and PIC
    # We use -DWITH_GFLAGS=ON and point to the exploded directory
    cmake -S . -B build \
    -D BUILD_SHARED_LIBS=OFF \
    -D CMAKE_POSITION_INDEPENDENT_CODE=ON \
    -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
    -D CMAKE_BUILD_TYPE=RelWithDebInfo \
    -D CMAKE_INSTALL_LIBDIR=lib \
    -D WITH_GFLAGS=OFF
        cmake --build build --target install
        
    # 4. Create Couchbase helper and package
    cd _build
    cat <<EOF > CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
FILE (COPY include DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF

    # Use GNU format for s390x libarchive compatibility
    tar --format=gnu --owner=0 --group=0 -czvf "$PACKAGE_GLOG.tgz" ./*
    md5sum "$PACKAGE_GLOG.tgz" | cut -d' ' -f1 > "$PACKAGE_GLOG.md5"

    cp "$PACKAGE_GLOG".* "$CACHE_DIRECTORY"

    printf -- "Finished building %s .\n" "$PACKAGE_GLOG"

}


function buildZstd() {
    source $PRESERVE_ENVARS
    NAME_ZSTD=zstd-cpp
    VERSION_ZSTD=1.5.0
    BUILD_ZSTD=4
    PACKAGE_ZSTD=$NAME_ZSTD-linux-s390x-$VERSION_ZSTD-$BUILD_ZSTD

    printf -- "Start building %s .\n" "$PACKAGE_ZSTD"
    if [ -d  $SOURCE_ROOT/zstd-$VERSION_ZSTD ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    wget https://github.com/facebook/zstd/archive/refs/tags/v$VERSION_ZSTD.tar.gz
    tar -xzvf v$VERSION_ZSTD.tar.gz
    cd zstd-$VERSION_ZSTD
    make DESTDIR=$(pwd)/_build install
    cd _build
    cp -r ./usr/local/* . && rm -drf usr bin share
    echo "${VERSION_ZSTD}-4" >VERSION.txt
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_ZSTD.tgz *
    MD5_ZSTD=($(md5sum $PACKAGE_ZSTD.tgz))
    echo $MD5_ZSTD >$PACKAGE_ZSTD.md5
    # Copy the package to destination
    cp $PACKAGE_ZSTD.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_ZSTD"
}

function setGitGlobalConfig() {
    user_name=$(git config user.name)
    user_email=$(git config user.email)
    set -e
    if [ -z ${user_name} ] || [ -z ${user_email} ]; then
        printf -- 'Set up git user\n'
        git config --global user.email "tester@email"
        git config --global user.name "tester"
    fi
}

function buildFolly() {
    buildJemalloc
    source $PRESERVE_ENVARS
    NAME_FOLLY=folly
    VERSION_FOLLY=v2022.05.23.00-couchbase
    BUILD_FOLLY=cb3_avx2
    PACKAGE_FOLLY=$NAME_FOLLY-linux-s390x-$VERSION_FOLLY-$BUILD_FOLLY

    printf -- "Start building %s .\n" "$PACKAGE_FOLLY"
    if [ -d  $SOURCE_ROOT/$NAME_FOLLY ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    JEMALLOC_BUILD=$SOURCE_ROOT/jemalloc/_build
    FMT_BUILD=$SOURCE_ROOT/fmt/_build
    GLOG_BUILD=$SOURCE_ROOT/glog/_build
    BOOST_BUILD=$SOURCE_ROOT/boost-1.86.0/_build
    DOUBLE_CONVERSION_BUILD=$SOURCE_ROOT/double-conversion/_build
    LIBEVENT_BUILD=$SOURCE_ROOT/libevent/_build
    OPENSSL_BUILD=$SOURCE_ROOT/openssl-3.5.7/_build
    SNAPPY_BUILD=$SOURCE_ROOT/snappy/_build
    ZSTD_BUILD=$SOURCE_ROOT/zstd-1.5.0/_build

    LIBRARIES="$JEMALLOC_BUILD/lib;$FMT_BUILD/lib;$GLOG_BUILD/lib;$BOOST_BUILD/lib;$DOUBLE_CONVERSION_BUILD/lib;$LIBEVENT_BUILD/lib;$OPENSSL_BUILD/lib;$SNAPPY_BUILD/lib;$ZSTD_BUILD/lib;"
    INCLUDES="$JEMALLOC_BUILD/include;$FMT_BUILD/include;$GLOG_BUILD/include;$BOOST_BUILD/include;$DOUBLE_CONVERSION_BUILD/include;$LIBEVENT_BUILD/include;$OPENSSL_BUILD/include;$SNAPPY_BUILD/include;$ZSTD_BUILD/include"

    cd $SOURCE_ROOT
    git clone -b $VERSION_FOLLY --depth 1 https://github.com/couchbasedeps/folly.git
    cd folly
    wget $PATCH_URL/folly.diff -P $SOURCE_ROOT/patch
    git apply $SOURCE_ROOT/patch/folly.diff
    sudo ldconfig /usr/local/lib64 /usr/local/lib

    cmake \
        -D CMAKE_INCLUDE_PATH=$INCLUDES \
        -D CMAKE_LIBRARY_PATH=$LIBRARIES \
        -D CMAKE_CXX_FLAGS="-fPIC -fvisibility=hidden" \
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D BUILD_SHARED_LIBS:STRING=OFF \
        -D Boost_INCLUDE_DIR=$BOOST_BUILD/include \
        -D Boost_ADDITIONAL_VERSIONS=1.82 \
        -D Boost_USE_STATIC_LIBS=ON \
        -D Boost_NO_SYSTEM_PATHS=ON \
        -D Boost_NO_BOOST_CMAKE=ON \
        -D BOOST_ROOT=$BOOST_BUILD \
        -D CMAKE_PREFIX_PATH=$FMT_BUILD \
        -D CMAKE_DISABLE_FIND_PACKAGE_ZLIB=TRUE .

    make -j$(nproc)
    make install
    cd _build
    echo "${VERSION_FOLLY}-${BUILD_FOLLY}" >VERSION.txt
    # Packaging build files
    tar -czvf $PACKAGE_FOLLY.tgz *
    MD5_FOLLY=($(md5sum $PACKAGE_FOLLY.tgz))
    echo $MD5_FOLLY >$PACKAGE_FOLLY.md5
    # Copy the package to destination
    cp $PACKAGE_FOLLY.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_FOLLY"
}

function buildGtest() {
    source $PRESERVE_ENVARS
    NAME_GTEST=googletest
    VERSION_GTEST=1.15.2
    BUILD_GTEST=cb1
    PACKAGE_GTEST=$NAME_GTEST-linux-s390x-$VERSION_GTEST-$BUILD_GTEST

    printf -- "Start building %s .\n" "$PACKAGE_GTEST"
    if [ -d  $SOURCE_ROOT/$NAME_GTEST ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b v$VERSION_GTEST --depth 1 https://github.com/google/googletest.git
    cd googletest
    cmake -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D CMAKE_INSTALL_LIBDIR=lib \
        -D CMAKE_CXX_STANDARD=17 \
        -D CMAKE_CXX_STANDARD_REQUIRED=ON \
        -D BUILD_SHARED_LIBS=OFF \
        -D gtest_force_shared_crt=ON .

    make -j$(nproc)
    make install
    cd _build
    rm -drf ./lib/pkgconfig
    # Packaging build files
    tar -czvf $PACKAGE_GTEST.tgz *
    MD5_GTEST=($(md5sum $PACKAGE_GTEST.tgz))
    echo $MD5_GTEST >$PACKAGE_GTEST.md5
    # Copy the package to destination
    cp $PACKAGE_GTEST.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_GTEST"
}

function buildZlib() {
    source $PRESERVE_ENVARS
    NAME_ZLIB=zlib
    VERSION_ZLIB=1.2.13
    BUILD_ZLIB=2
    PACKAGE_ZLIB=$NAME_ZLIB-linux-s390x-$VERSION_ZLIB-$BUILD_ZLIB

    printf -- "Start building %s .\n" "$PACKAGE_ZLIB"
    if [ -d  $SOURCE_ROOT/$NAME_ZLIB ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b v$VERSION_ZLIB --depth 1 https://github.com/madler/zlib.git
    cd zlib

    ./configure --prefix=$(pwd)/_build --64
    make -j$(nproc)
    make install
    cd _build
    echo "${VERSION_ZLIB}-2" >VERSION.txt
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_ZLIB.tgz *
    MD5_ZLIB=($(md5sum $PACKAGE_ZLIB.tgz))
    echo $MD5_ZLIB >$PACKAGE_ZLIB.md5
    # Copy the package to destination
    cp $PACKAGE_ZLIB.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_ZLIB"
}

function buildGrpc() {
    source $PRESERVE_ENVARS
    NAME_GRPC=grpc
    VERSION_GRPC=1.78.1
    BUILD_GRPC=1
    PACKAGE_GRPC=$NAME_GRPC-linux-s390x-$VERSION_GRPC-$BUILD_GRPC

    printf -- "Start building %s .\n" "$PACKAGE_GRPC"
    if [ -d  $SOURCE_ROOT/$NAME_GRPC ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b v$VERSION_GRPC https://github.com/grpc/grpc
    cd grpc/
    git submodule update --init --recursive

    if [ $ID$VERSION_ID == "ubuntu22.04" ] || [ $ID$VERSION_ID == "ubuntu24.04" ] || [ $ID$VERSION_ID == "rhel9."* ]; then
        sed -i '59i #undef SIGSTKSZ' third_party/abseil-cpp/absl/debugging/failure_signal_handler.cc
        sed -i '60i #define SIGSTKSZ 16384' third_party/abseil-cpp/absl/debugging/failure_signal_handler.cc
    fi
    if [ $ID$VERSION_ID == "rhel9."* ]; then
        sed -i '20i #include <limits>' third_party/abseil-cpp/absl/flags/usage_config.cc
    fi
    BUILD_DIR=$(pwd)/_build
    # Point to zlib build file.
    ZLIB_BUILD_DIR=$SOURCE_ROOT/zlib/_build
    # Point to OpenSSL build file.
    OPENSSL_BUILD_DIR=$SOURCE_ROOT/openssl-3.5.7/_build
    (
        cd third_party/abseil-cpp
        cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
            -DCMAKE_INSTALL_PREFIX="$BUILD_DIR" .
         make -j$(nproc) install
    )
    (
        cd third_party/protobuf
        CXXFLAGS="-fcommon" cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
            -DCMAKE_INSTALL_PREFIX="$BUILD_DIR" \
            -Dprotobuf_BUILD_TESTS=OFF \
            -Dprotobuf_ABSL_PROVIDER=package \
            -DCMAKE_PREFIX_PATH="$BUILD_DIR" \
            -D CMAKE_PREFIX_PATH="$ZLIB_BUILD_DIR" .
        make -j$(nproc) install
    )
    (
        cd third_party/cares/cares
        cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
            -DCMAKE_INSTALL_PREFIX="$BUILD_DIR" \
            -DCARES_STATIC=ON -DCARES_STATIC_PIC=ON -DCARES_SHARED=OFF .
        make -j$(nproc) install
    )
    (
        cd third_party/re2
        cmake -DCMAKE_BUILD_TYPE=RelWithDebInfo \
            -DCMAKE_INSTALL_PREFIX="$BUILD_DIR" .
        make -j$(nproc) install
    )
    cmake -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D CMAKE_INSTALL_PREFIX=$BUILD_DIR \
        -D CMAKE_PREFIX_PATH="$ZLIB_BUILD_DIR;$OPENSSL_BUILD_DIR;$BUILD_DIR" \
        -DgRPC_INSTALL=ON \
        -DgRPC_BUILD_TESTS=OFF \
        -DgRPC_ABSL_PROVIDER=package     \
        -DgRPC_PROTOBUF_PROVIDER=package \
        -DgRPC_ZLIB_PROVIDER=package \
        -DgRPC_CARES_PROVIDER=package \
        -DgRPC_RE2_PROVIDER=package  \
        -DgRPC_SSL_PROVIDER=package \
        -D CMAKE_INSTALL_LIBDIR=lib .
    make -j$(nproc) install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_GRPC.tgz *
    MD5_GRPC=($(md5sum $PACKAGE_GRPC.tgz))
    echo $MD5_GRPC >$PACKAGE_GRPC.md5
    # Copy the package to destination
    cp $PACKAGE_GRPC.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_GRPC"
}

function buildJemalloc() {
    source $PRESERVE_ENVARS
    NAME_JEMALLOC=jemalloc
    VERSION_JEMALLOC=5.3.0
    BUILD_JEMALLOC=17
    PACKAGE_JEMALLOC=$NAME_JEMALLOC-linux-s390x-$VERSION_JEMALLOC-$BUILD_JEMALLOC

    printf -- "Start building %s .\n" "$PACKAGE_JEMALLOC"
    if [ -d  $SOURCE_ROOT/$NAME_JEMALLOC ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b $VERSION_JEMALLOC --depth 1 https://github.com/couchbasedeps/jemalloc.git
    cd jemalloc
    configure_args="--prefix=$(pwd)/_build \
   --with-jemalloc-prefix=je_ \
   --disable-cache-oblivious \
   --disable-zone-allocator \
   --disable-initial-exec-tls \
   --disable-cxx \
   --enable-prof \
   --libdir=$(pwd)/_build/lib"

    ./autogen.sh ${configure_args}
    make -j8 build_lib_shared
    make -j8 check
    make install_lib_shared install_include install_bin

    configure_args="--prefix=$(pwd)/_build \
   --with-jemalloc-prefix=je_ \
   --enable-debug \
   --disable-cache-oblivious \
   --disable-zone-allocator \
   --disable-initial-exec-tls \
   --disable-cxx \
   --enable-prof \
   --with-install-suffix=d \
   --libdir=$(pwd)/_build/lib"

    CFLAGS=-Og ./autogen.sh ${configure_args}
    make -j8 build_lib_shared
    make -j8 check
    make install_lib_shared

    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY bin/jeprof DESTINATION "\${CMAKE_INSTALL_PREFIX}/bin")
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    mkdir -p cmake && cd cmake
    wget https://raw.githubusercontent.com/couchbase/build-tools/master/cbdeps/jemalloc/package/cmake/JemallocConfig.cmake

    cd $SOURCE_ROOT/jemalloc/_build
    # Packaging build files
    tar -czvf $PACKAGE_JEMALLOC.tgz *
    MD5_JEMALLOC=($(md5sum $PACKAGE_JEMALLOC.tgz))
    echo $MD5_JEMALLOC >$PACKAGE_JEMALLOC.md5
    # Copy the package to destination
    cp $PACKAGE_JEMALLOC.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_JEMALLOC"
}

function buildJemalloc_noprefix() {
    source $PRESERVE_ENVARS
    NAME_JEMALLOC=jemalloc_noprefix
    VERSION_JEMALLOC=5.2.1
    BUILD_JEMALLOC=12
    PACKAGE_JEMALLOC=$NAME_JEMALLOC-linux-s390x-$VERSION_JEMALLOC-$BUILD_JEMALLOC

    if [ -f "$CACHE_DIRECTORY/$PACKAGE_JEMALLOC.tgz" ]; then
        printf -- "Package %s already exists. Skipping.\n" "$PACKAGE_JEMALLOC"
        return 0
    fi

    printf -- "Start building %s .\n" "$PACKAGE_JEMALLOC"
    if [ -d  $SOURCE_ROOT/$NAME_JEMALLOC ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b $VERSION_JEMALLOC --depth 1 https://github.com/couchbasedeps/jemalloc.git jemalloc_noprefix
    cd jemalloc_noprefix
    configure_args="--prefix=$(pwd)/_build \
   --with-jemalloc-prefix= \
   --with-install-suffix=_noprefix \
   --enable-prof \
   --libdir=$(pwd)/_build/lib"

    ./autogen.sh ${configure_args}
    make -j8 build_lib_shared
    #make -j8 check
    make install_lib_shared install_include install_bin

    configure_args="--prefix=$(pwd)/_build \
   --with-jemalloc-prefix= \
   --enable-debug \
   --with-install-suffix=_noprefix \
   --enable-prof \
   --with-install-suffix=_noprefixd \
   --libdir=$(pwd)/_build/lib"

    CFLAGS=-Og ./autogen.sh ${configure_args}
    make -j8 build_lib_shared
    #make -j8 check
    make install_lib_shared

    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY bin/jeprof DESTINATION "\${CMAKE_INSTALL_PREFIX}/bin")
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF

    mkdir -p cmake && cd cmake
    wget https://raw.githubusercontent.com/couchbase/build-tools/master/cbdeps/jemalloc_noprefix/package/cmake/Jemalloc_noprefixConfig.cmake
    # mv Jemalloc_noprefixConfig.cmake Jemalloc_NoprefixConfig.cmake
    cd $SOURCE_ROOT/jemalloc_noprefix/_build
    # Packaging build files
    tar -czvf $PACKAGE_JEMALLOC.tgz *
    MD5_JEMALLOC=($(md5sum $PACKAGE_JEMALLOC.tgz))
    echo $MD5_JEMALLOC >$PACKAGE_JEMALLOC.md5
    # Copy the package to destination
    cp $PACKAGE_JEMALLOC.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_JEMALLOC"
}

function buildJson() {
    source $PRESERVE_ENVARS
    NAME_JSON=json
    VERSION_JSON=3.11.3
    BUILD_JSON=cb2
    PACKAGE_JSON=$NAME_JSON-linux-s390x-$VERSION_JSON-$BUILD_JSON

    printf -- "Start building %s .\n" "$PACKAGE_JSON"
    if [ -d  $SOURCE_ROOT/$NAME_JSON ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b v$VERSION_JSON --depth 1 https://github.com/nlohmann/json
    cd $SOURCE_ROOT/json
    cmake -D CMAKE_INSTALL_PREFIX=$(pwd)/_build -D CMAKE_BUILD_TYPE=RelWithDebInfo -D JSON_BuildTests=OFF -D JSON_Install=ON -D JSON_MultipleHeaders=ON -D JSON_SystemInclude=ON -D CMAKE_INSTALL_LIBDIR=lib
    cmake --build . --target install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_JSON.tgz *
    MD5_JSON=($(md5sum $PACKAGE_JSON.tgz))
    echo $MD5_JSON >$PACKAGE_JSON.md5
    # Copy the package to destination
    cp $PACKAGE_JSON.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_JSON"
}

function buildLiburing() {
    source $PRESERVE_ENVARS
    NAME_LIBURING=liburing
    VERSION_LIBURING=0.6
    BUILD_LIBURING=3
    PACKAGE_LIBURING=$NAME_LIBURING-linux-s390x-$VERSION_LIBURING-$BUILD_LIBURING

    printf -- "Start building %s .\n" "$PACKAGE_LIBURING"
    if [ -d  $SOURCE_ROOT/$NAME_LIBURING ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone https://github.com/axboe/liburing.git
    cd liburing
    set +e
    git checkout liburing-$VERSION_LIBURING
    setGitGlobalConfig
    if [[ $DISTRO != rhel8* ]]; then
        git cherry-pick 8aac320ae8445c5434ab3be1761414a5247e5d42
    fi
    set -e
    sed -i 's/|\sMAP_HUGE_2MB\s//g' ./test/io_uring_register.c
    ./configure --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_LIBURING.tgz *
    MD5_LIBURING=($(md5sum $PACKAGE_LIBURING.tgz))
    echo $MD5_LIBURING >$PACKAGE_LIBURING.md5
    # Copy the package to destination
    cp $PACKAGE_LIBURING.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_LIBURING"
}

function buildLibuv() {
    source $PRESERVE_ENVARS
    NAME_LIBUV=libuv
    VERSION_LIBUV=1.20.3
    BUILD_LIBUV=23
    PACKAGE_LIBUV=$NAME_LIBUV-linux-s390x-$VERSION_LIBUV-$BUILD_LIBUV

    printf -- "Start building %s .\n" "$PACKAGE_LIBUV"
    if [ -d  $SOURCE_ROOT/$NAME_LIBUV ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    git clone -b v$VERSION_LIBUV --depth 1 https://github.com/couchbasedeps/libuv
    cd libuv
    ./autogen.sh
    ./configure --disable-silent-rules --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_LIBUV.tgz *
    MD5_LIBUV=($(md5sum $PACKAGE_LIBUV.tgz))
    echo $MD5_LIBUV >$PACKAGE_LIBUV.md5
    # Copy the package to destination
    cp $PACKAGE_LIBUV.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_LIBUV"
}

function buildLz4() {
    source $PRESERVE_ENVARS
    NAME_LZ4=lz4
    VERSION_LZ4=1.10.0
    BUILD_LZ4=2
    PACKAGE_LZ4=$NAME_LZ4-linux-s390x-$VERSION_LZ4-$BUILD_LZ4

    printf -- "Start building %s .\n" "$PACKAGE_LZ4"
    if [ -d  $SOURCE_ROOT/$NAME_LZ4-$VERSION_LZ4 ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    wget https://github.com/lz4/lz4/archive/refs/tags/v$VERSION_LZ4.tar.gz
    tar -xzf v$VERSION_LZ4.tar.gz
    cd lz4-$VERSION_LZ4
    make -j$(nproc)
    make DESTDIR=$(pwd)/_build install
    hash -r
    cd _build
    cp -r ./usr/local/* . && rm -drf usr
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_LZ4.tgz *
    MD5_LZ4=($(md5sum $PACKAGE_LZ4.tgz))
    echo $MD5_LZ4 >$PACKAGE_LZ4.md5
    # Copy the package to destination
    cp $PACKAGE_LZ4.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_LZ4"
}

function buildNumctl() {
    source $PRESERVE_ENVARS
    NAME_NUMCTL=numactl
    VERSION_NUMCTL=2.0.11
    BUILD_NUMCTL=cb4
    PACKAGE_NUMCTL=$NAME_NUMCTL-linux-s390x-$VERSION_NUMCTL-$BUILD_NUMCTL

    printf -- "Start building %s .\n" "$PACKAGE_NUMCTL"
    if [ -d  $SOURCE_ROOT/$NAME_NUMCTL ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    # v2.0.11 doesn't work on some distros
    git clone -b v2.0.14 --depth 1 https://github.com/numactl/numactl.git
    cd numactl
    ./autogen.sh
    ./configure --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    rm -dfr share bin
    # Packaging build files
    tar -czvf $PACKAGE_NUMCTL.tgz *
    MD5_NUMCTL=($(md5sum $PACKAGE_NUMCTL.tgz))
    echo $MD5_NUMCTL >$PACKAGE_NUMCTL.md5
    # Copy the package to destination
    cp $PACKAGE_NUMCTL.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_NUMCTL"
}

function buildPcre() {
    source $PRESERVE_ENVARS
    NAME_PCRE=pcre
    VERSION_PCRE=8.44
    BUILD_PCRE=cb4
    PACKAGE_PCRE=$NAME_PCRE-linux-s390x-$VERSION_PCRE-$BUILD_PCRE

    printf -- "Start building %s .\n" "$PACKAGE_PCRE"
    if [ -d  $SOURCE_ROOT/$NAME_PCRE-$VERSION_PCRE ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi


    cd $SOURCE_ROOT
    wget https://sourceforge.net/projects/pcre/files/pcre/$VERSION_PCRE/pcre-$VERSION_PCRE.tar.gz
    tar -xzf pcre-$VERSION_PCRE.tar.gz
    cd pcre-$VERSION_PCRE
    ./configure --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY bin lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_PCRE.tgz *
    MD5_PCRE=($(md5sum $PACKAGE_PCRE.tgz))
    echo $MD5_PCRE >$PACKAGE_PCRE.md5
    # Copy the package to destination
    cp $PACKAGE_PCRE.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_PCRE"
}

function buildPrometheus() {
    source $PRESERVE_ENVARS
    cd $SOURCE_ROOT
    NAME_PROM=prometheus
    VERSION_PROM=2.53.5
    BUILD_PROM=9
    PACKAGE_PROM=$NAME_PROM-linux-s390x-$VERSION_PROM-$BUILD_PROM
    printf -- "Start building %s .\n" "$PACKAGE_PROM"
    if [ -d  $GOPATH/src/github.com/$NAME_PROM ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    wget https://nodejs.org/dist/v20.15.0/node-v20.15.0-linux-s390x.tar.xz --no-check-certificate
    tar xf node-v20.15.0-linux-s390x.tar.xz
    export PATH=$SOURCE_ROOT/node-v20.15.0-linux-s390x/bin:$PATH
    echo "export PATH=$SOURCE_ROOT/node-v20.15.0-linux-s390x/bin:$PATH" >> $PRESERVE_ENVARS
    npm install -g yarn
    mkdir -p $GOPATH/src/github.com
    cd $GOPATH/src/github.com
    git clone -b v$VERSION_PROM --depth 1 https://github.com/couchbasedeps/prometheus.git
    cd prometheus
    make build
    mkdir -p _build/bin && cp prometheus _build/bin && cd _build
    echo "${VERSION_PROM}-${BUILD_PROM}" >VERSION.txt
    mkdir -p META
    go version | cut -d ' ' -f 3 > META/go-version.txt
    cat <<EOF >CMakeLists.txt
FILE (COPY bin DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_PROM.tgz *
    MD5_PROM=($(md5sum $PACKAGE_PROM.tgz))
    echo $MD5_PROM >$PACKAGE_PROM.md5
    # Copy the package to destination
    cp $PACKAGE_PROM.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_PROM"
}

function buildPromcpp() {
    source $PRESERVE_ENVARS
    NAME_PROMCPP=prometheus-cpp
    VERSION_PROMCPP=v1.2.1-couchbase
    BUILD_PROMCPP=cb1
    PACKAGE_PROMCPP=$NAME_PROMCPP-linux-s390x-$VERSION_PROMCPP-$BUILD_PROMCPP

    printf -- "Start building %s .\n" "$PACKAGE_PROMCPP"
    if [ -d  $SOURCE_ROOT/$NAME_PROMCPP ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    # Point to zlib build file.
    ZLIB_BUILD_DIR=$SOURCE_ROOT/zlib/_build

    cd $SOURCE_ROOT
    git clone -b $VERSION_PROMCPP --depth 1 https://github.com/couchbasedeps/prometheus-cpp.git
    cd prometheus-cpp
    git submodule init
    git submodule update
    mkdir _build
    cd _build

    cmake -DBUILD_SHARED_LIBS=OFF \
        -D ENABLE_PUSH=OFF \
        -D CMAKE_POSITION_INDEPENDENT_CODE=ON \
        -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D ZLIB_ROOT=$ZLIB_BUILD_DIR \
        -D CMAKE_INSTALL_LIBDIR=lib ..

    make -j$(nproc)
    make install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_PROMCPP.tgz *
    MD5_PROMCPP=($(md5sum $PACKAGE_PROMCPP.tgz))
    echo $MD5_PROMCPP >$PACKAGE_PROMCPP.md5
    # Copy the package to destination
    cp $PACKAGE_PROMCPP.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_PROMCPP"
}

function buildProtoc() {
    source $PRESERVE_ENVARS
    NAME_PROTOC=protoc-gen-go
    VERSION_PROTOC=1.2.5
    BUILD_PROTOC=7
    PACKAGE_PROTOC=$NAME_PROTOC-linux-s390x-$VERSION_PROTOC-$BUILD_PROTOC

    printf -- "Start building %s .\n" "$PACKAGE_PROTOC"
    if [ -d  $SOURCE_ROOT/$NAME_PROTOC ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    mkdir -p $SOURCE_ROOT/protoc-gen-go/bin && cd $SOURCE_ROOT/protoc-gen-go
    go install github.com/golang/protobuf/protoc-gen-go@v1.2.0
    cp $GOPATH/bin/protoc-gen-go ./bin
    # Packaging build files
    tar -czvf $PACKAGE_PROTOC.tgz *
    MD5_PROTOC=($(md5sum $PACKAGE_PROTOC.tgz))
    echo $MD5_PROTOC >$PACKAGE_PROTOC.md5
    # Copy the package to destination
    cp $PACKAGE_PROTOC.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_PROTOC"
}

function buildSpdlog() {
    source $PRESERVE_ENVARS
    NAME_SPDLOG=spdlog
    VERSION_SPDLOG=v1.15.0
    BUILD_SPDLOG=cb4
    PACKAGE_SPDLOG=$NAME_SPDLOG-linux-s390x-$VERSION_SPDLOG-$BUILD_SPDLOG

    printf -- "Start building %s .\n" "$PACKAGE_SPDLOG"
    if [ -d  $SOURCE_ROOT/$NAME_SPDLOG ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    # Point to fmt build file.
    FMT_BUILD_DIR=$SOURCE_ROOT/fmt/_build
    git clone -b $VERSION_SPDLOG --depth 1 https://github.com/gabime/spdlog.git
    cd spdlog
    wget https://raw.githubusercontent.com/couchbase/tlm/8.0.0/deps/packages/spdlog/custom_level_names.patch
    git apply custom_level_names.patch
    mkdir build && cd build
    cmake \
        -D CMAKE_CXX_VISIBILITY_PRESET=hidden \
        -D CMAKE_POSITION_INDEPENDENT_CODE=ON \
        -D SPDLOG_BUILD_EXAMPLE=OFF \
        -D SPDLOG_FMT_EXTERNAL=ON \
        -D CMAKE_PREFIX_PATH=$FMT_BUILD_DIR \
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D CMAKE_INSTALL_LIBDIR=lib ..

    make -j$(nproc)
    make install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_SPDLOG.tgz *
    MD5_SPDLOG=($(md5sum $PACKAGE_SPDLOG.tgz))
    echo $MD5_SPDLOG >$PACKAGE_SPDLOG.md5
    # Copy the package to destination
    cp $PACKAGE_SPDLOG.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_SPDLOG"
}

function buildLibsodium() {
    source $PRESERVE_ENVARS
    NAME_LIBSODIUM=libsodium
    VERSION_LIBSODIUM=1.0.21
    BUILD_LIBSODIUM=1
    PACKAGE_LIBSODIUM=$NAME_LIBSODIUM-linux-s390x-$VERSION_LIBSODIUM-$BUILD_LIBSODIUM

    printf -- "Start building %s .\n" "$PACKAGE_LIBSODIUM"
    if [ -d  $SOURCE_ROOT/$NAME_LIBSODIUM-$VERSION_LIBSODIUM ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    wget https://download.libsodium.org/libsodium/releases/libsodium-${VERSION_LIBSODIUM}.tar.gz
    tar -xzf libsodium-${VERSION_LIBSODIUM}.tar.gz
    cd libsodium-${VERSION_LIBSODIUM}
    ./configure --prefix=$(pwd)/_build --libdir=$(pwd)/_build/lib
    make -j$(nproc)
    make install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_LIBSODIUM.tgz *
    MD5_LIBSODIUM=($(md5sum $PACKAGE_LIBSODIUM.tgz))
    echo $MD5_LIBSODIUM >$PACKAGE_LIBSODIUM.md5
    # Copy the package to destination
    cp $PACKAGE_LIBSODIUM.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_LIBSODIUM"
}

#faiss requires this dependency
function buildOpenblas() {
    source $PRESERVE_ENVARS
    NAME_OPENBLAS=OpenBLAS
    VERSION_OPENBLAS=0.3.28
    BUILD_OPENBLAS=1
    PACKAGE_OPENBLAS=$NAME_OPENBLAS-linux-s390x-$VERSION_OPENBLAS-$BUILD_OPENBLAS

    printf -- "Start building %s .\n" "$PACKAGE_OPENBLAS"
    if [ -d  $SOURCE_ROOT/$NAME_OPENBLAS ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b v$VERSION_OPENBLAS --depth 1 https://github.com/xianyi/OpenBLAS.git
    cd OpenBLAS
    make -j$(nproc)
    make PREFIX=$(pwd)/_build install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_OPENBLAS.tgz *
    MD5_OPENBLAS=($(md5sum $PACKAGE_OPENBLAS.tgz))
    echo $MD5_OPENBLAS >$PACKAGE_OPENBLAS.md5
    # Copy the package to destination
    cp $PACKAGE_OPENBLAS.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_OPENBLAS"
}

function buildFAISS(){
    buildOpenblas
    source $PRESERVE_ENVARS
    NAME_FAISS=faiss
    VERSION_FAISS=1.11.0
    BUILD_FAISS=6_avx2
    PACKAGE_FAISS=$NAME_FAISS-linux-s390x-$VERSION_FAISS-$BUILD_FAISS
    printf -- "Start building %s .\n" "$PACKAGE_FAISS"
    if [ -d  $SOURCE_ROOT/$NAME_FAISS ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi
    cd $SOURCE_ROOT
    git clone -b v$VERSION_FAISS --depth 1 https://github.com/facebookresearch/faiss.git
    cd faiss
    cmake \
        -DFAISS_ENABLE_GPU=OFF \
        -DMKL_LIBRARIES=$SOURCE_ROOT/OpenBLAS/_build/lib \
        -DFAISS_ENABLE_PYTHON=OFF \
        -DBUILD_TESTING=OFF\
        -DCMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -DCMAKE_INSTALL_LIBDIR=$(pwd)/_build/lib
    make -j$(nproc) install
    cd _build
    cat <<EOF >CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_FAISS.tgz *
    MD5_FAISS=($(md5sum $PACKAGE_FAISS.tgz))
    echo $MD5_FAISS >$PACKAGE_FAISS.md5
    # Copy the package to destination
    cp $PACKAGE_FAISS.* $CACHE_DIRECTORY
}

function buildSimdutf() {
    source $PRESERVE_ENVARS
    NAME_SIMDUTF=simdutf
    VERSION_SIMDUTF=7.0.0
    BUILD_SIMDUTF=2_generic
    PACKAGE_SIMDUTF=$NAME_SIMDUTF-linux-s390x-$VERSION_SIMDUTF-$BUILD_SIMDUTF

    printf -- "Start building %s .\n" "$PACKAGE_SIMDUTF"
    if [ -d  $SOURCE_ROOT/$NAME_SIMDUTF ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone -b v$VERSION_SIMDUTF --depth 1 https://github.com/simdutf/simdutf.git
    cd simdutf
    cmake\
        -D CMAKE_BUILD_TYPE=RelWithDebInfo \
        -D CMAKE_CXX_STANDARD=17 \
        -D CMAKE_CXX_STANDARD_REQUIRED=ON \
        -D BUILD_SHARED_LIBS=OFF \
        -D CMAKE_INSTALL_PREFIX=$(pwd)/_build \
        -D CMAKE_INSTALL_LIBDIR=lib
    make -j$(nproc)
    make PREFIX=$(pwd)/_build install
    cd _build
    # Packaging build files
    tar -czvf $PACKAGE_SIMDUTF.tgz *
    MD5_SIMDUTF=($(md5sum $PACKAGE_SIMDUTF.tgz))
    echo $MD5_SIMDUTF >$PACKAGE_SIMDUTF.md5
    # Copy the package to destination
    cp $PACKAGE_SIMDUTF.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_SIMDUTF"
}

#V8 needs this tool
function buildDepotTools() {
    source $PRESERVE_ENVARS

    printf -- "Start building depot tools .\n"
    if [ -d  $SOURCE_ROOT/depot_tools ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone https://chromium.googlesource.com/chromium/tools/depot_tools.git
    cd $SOURCE_ROOT/depot_tools
    git checkout 98b7273c8d49aba8d200a568c0d300fdb4d707fd
    echo "export PATH=$PATH:$SOURCE_ROOT/depot_tools/" >> $PRESERVE_ENVARS
    echo 'export VPYTHON_BYPASS="manually managed python not supported by chrome operations"' >> $PRESERVE_ENVARS
    echo "export DEPOT_TOOLS_UPDATE=0" >> $PRESERVE_ENVARS
}

#V8 needs this tool
function buildGn() {
    source $PRESERVE_ENVARS

    printf -- "Start building gn .\n"
    if [ -d  $SOURCE_ROOT/gn ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    git clone https://gn.googlesource.com/gn
    cd gn
    git checkout ab638bd7cbb9ac8468bf2fbe60c74ed4706a14a7
    sed -i -e 's/-Wl,--icf=all//g' ./build/gen.py
    sed -i -e 's/-Werror//g' ./build/gen.py
    python3 build/gen.py
    ninja -C out gn gn_unittests
    out/gn_unittests
    echo "export PATH=$SOURCE_ROOT/gn/out:$PATH" >> $PRESERVE_ENVARS
}

function buildV8() {
    buildDepotTools
    buildGn

    source $PRESERVE_ENVARS
    NAME_V8=v8
    VERSION_V8=13.4.115
    V8_GIT_TAG=13.4.114.21  # cbdeps label 13.4.115 is not an upstream V8 tag
    BUILD_V8=3
    PACKAGE_V8=$NAME_V8-linux-s390x-$VERSION_V8-$BUILD_V8

    printf -- "Start building %s .\n" "$PACKAGE_V8"
    if [ -d  $SOURCE_ROOT/$NAME_V8 ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    sudo ldconfig /usr/local/lib64 /usr/local/lib
    cat >.gclient <<EOF
solutions = [
  {
    "url": "https://chromium.googlesource.com/v8/v8.git@$V8_GIT_TAG",
    "managed": False,
    "name": "v8",
    "deps_file": "DEPS",
  },
];
EOF
    export DEPOT_TOOLS_UPDATE=0
    gclient sync --nohooks



    cd v8
    wget $PATCH_URL/v8.diff -P $SOURCE_ROOT/patch
    git apply $SOURCE_ROOT/patch/v8.diff
    sed -i 's/-Wl,-z,relro/-Wl,-z,relro,-lstdc++/' ./build/config/compiler/BUILD.gn
    sed -i 's/-mmark-bti-property//g' third_party/icu/BUILD.gn
    sed -ie 's/toolprefix = ".*"/toolprefix = ""/' build/toolchain/linux/BUILD.gn
    V8_ARGS='is_component_build=true target_cpu="s390x" v8_target_cpu="s390x" use_goma=false goma_dir="None" v8_enable_backtrace=true treat_warnings_as_errors=false is_clang=false use_custom_libcxx_for_host=false use_custom_libcxx=false v8_use_external_startup_data=false use_sysroot=false use_gold=false linux_use_bundled_binutils=false v8_enable_pointer_compression=false fatal_linker_warnings=false'
    # build release
    gn gen out/s390x.release --args="$V8_ARGS is_debug=false"
    LD_LIBRARY_PATH=$SOURCE_ROOT/v8/out/s390x.release ninja -C $SOURCE_ROOT/v8/out/s390x.release -j$(nproc)
    gn gen out/s390x.debug --args="$V8_ARGS is_debug=true v8_optimized_debug=true symbol_level=1 v8_enable_slow_dchecks=true"
    LD_LIBRARY_PATH=$SOURCE_ROOT/v8/out/s390x.debug ninja -C $SOURCE_ROOT/v8/out/s390x.debug -j4

    INSTALL_DIR=$(pwd)/_build
    mkdir -p \
        $INSTALL_DIR/lib/Release \
        $INSTALL_DIR/lib/Debug \
        $INSTALL_DIR/include/libplatform \
        $INSTALL_DIR/include/cppgc \
        $INSTALL_DIR/include/unicode
    (
        cd out/s390x.release
        cp -avi libv8*.* $INSTALL_DIR/lib/Release
        cp -avi libchrome*.* $INSTALL_DIR/lib/Release
        cp -avi libcppgc*.* $INSTALL_DIR/lib/Release
        cp -avi libicu*.* $INSTALL_DIR/lib/Release
        cp -avi icu*.* $INSTALL_DIR/lib/Release
        cp -avi libthird_party*.* $INSTALL_DIR/lib/Release
        rm -f $INSTALL_DIR/lib/Release/*.TOC
        rm -f $INSTALL_DIR/lib/Release/*for_testing*
        rm -f $INSTALL_DIR/lib/Release/*debug_helper*
    )
    (
        cd include
        cp -avi v8*.h $INSTALL_DIR/include
        cp -avi libplatform/[a-z]*.h $INSTALL_DIR/include/libplatform
        cp -avi cppgc/* $INSTALL_DIR/include/cppgc
    )
    (
        cd third_party/icu/source/common/unicode
        cp -avi *.h $INSTALL_DIR/include/unicode
    )
    (
        cd third_party/icu/source/io/unicode
        cp -avi *.h $INSTALL_DIR/include/unicode
    )
    (
        cd third_party/icu/source/i18n/unicode
        cp -avi *.h $INSTALL_DIR/include/unicode
    )
    (
        cd third_party/icu/source/extra/uconv/unicode
        cp -avi *.h $INSTALL_DIR/include/unicode
    )
    (
        cd out/s390x.debug
        cp -avi libv8*.* $INSTALL_DIR/lib/Debug
        cp -avi libchrome*.* $INSTALL_DIR/lib/Debug
        cp -avi libcppgc*.* $INSTALL_DIR/lib/Debug
        cp -avi libicu*.* $INSTALL_DIR/lib/Debug
        cp -avi icu*.* $INSTALL_DIR/lib/Debug
        cp -avi libthird_party*.* $INSTALL_DIR/lib/Debug
        rm -f $INSTALL_DIR/lib/Debug/*.TOC
        rm -f $INSTALL_DIR/lib/Debug/*for_testing*
        rm -f $INSTALL_DIR/lib/Debug/*debug_helper*
    )

    cd _build
    cat <<EOF >CMakeLists.txt
FILE(MAKE_DIRECTORY \${CMAKE_INSTALL_PREFIX}/bin)

# Determine which directory to copy libs from
IF (CMAKE_BUILD_TYPE STREQUAL "Debug" AND
    IS_DIRECTORY "\${CMAKE_CURRENT_SOURCE_DIR}/lib/Debug")
    SET (LIB_DIR Debug)
ELSE()
    SET (LIB_DIR Release)
ENDIF ()

FILE (COPY lib/\${LIB_DIR}/
      DESTINATION "\${CMAKE_INSTALL_PREFIX}/lib"
      PATTERN .dat EXCLUDE)
FILE (COPY lib/\${LIB_DIR}/icudtb.dat DESTINATION "\${CMAKE_INSTALL_PREFIX}/bin")
EOF
    # Packaging build files
    tar -czvf $PACKAGE_V8.tgz *
    MD5_V8=($(md5sum $PACKAGE_V8.tgz))
    echo $MD5_V8 >$PACKAGE_V8.md5
    # Copy the package to destination
    cp $PACKAGE_V8.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_V8"
}

function buildSSH() {
    source $PRESERVE_ENVARS
    printf -- "Start building %s .\n" "openssh-9.4p1"
    if [ -d  $SOURCE_ROOT/openssh-10.1p1 ]; then
        printf -- "The file already exists. Nothing to do. \n"
        return 0
    fi

    cd $SOURCE_ROOT
    wget https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-10.1p1.tar.gz
    tar -xzf openssh-10.1p1.tar.gz
    cd openssh-10.1p1
    ./configure --prefix=/usr/local --with-ssl-dir=$OPENSSL_ROOT_DIR
    make -j$(nproc)
    set +e
    sudo useradd -r -d /var/empty -s /sbin/nologin sshd
    set -e
    sudo make install
    ssh -V
}

function buildAWSSDK() {
    source $PRESERVE_ENVARS
    NAME_AWS=AWSSDK
    VERSION_AWS=1.11.450
    BUILD_AWS=2
    PACKAGE_AWS=$NAME_AWS-linux-s390x-$VERSION_AWS-$BUILD_AWS

    if [ -f "$CACHE_DIRECTORY/$PACKAGE_AWS.tgz" ]; then
        printf -- "Package %s already exists. Skipping.\n" "$PACKAGE_AWS"
        return 0
    fi

    printf -- "Start building %s .\n" "$PACKAGE_AWS"
    cd $SOURCE_ROOT
    if [ ! -d aws-sdk-cpp ]; then
        git clone --recurse-submodules -b "$VERSION_AWS" --depth 1 \
            https://github.com/aws/aws-sdk-cpp.git
    else
        echo "aws-sdk-cpp already exists, skipping clone"
    fi
    if [[ "$ID$VERSION_ID" == rhel9.* ]]; then
        wget $PATCH_URL/aws-c-cal.diff -P $SOURCE_ROOT/patch
        cd aws-sdk-cpp/crt/aws-crt-cpp/crt/aws-c-cal
        git apply $SOURCE_ROOT/patch/aws-c-cal.diff
    fi
    cd $SOURCE_ROOT/aws-sdk-cpp
    mkdir -p build && cd build
    cmake .. -DCMAKE_BUILD_TYPE=RelWithDebInfo -DBUILD_ONLY="core;s3;transfer" -DBUILD_SHARED_LIBS=OFF -DENABLE_UNITY_BUILD=ON -DCMAKE_INSTALL_PREFIX=$(pwd)/_build -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON -DENABLE_TESTING=OFF
    make -j$(nproc)
    make install
    
    cd _build
    cat <<EOF > CMakeLists.txt
FILE (COPY lib DESTINATION "\${CMAKE_INSTALL_PREFIX}")
FILE (COPY include DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF
    # Ensure headers are actually there
    if [ ! -d "include" ]; then cp -r ../../aws-cpp-sdk-core/include . ; fi

    tar --format=gnu --owner=0 --group=0 -czvf $PACKAGE_AWS.tgz ./*
    md5sum $PACKAGE_AWS.tgz | cut -d' ' -f1 > $PACKAGE_AWS.md5
    cp $PACKAGE_AWS.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_AWS"
}

function buildFastFloat() {
    source $PRESERVE_ENVARS
    NAME_FF=fast_float
    VERSION_FF=v7.0.0
    BUILD_FF=1
    PACKAGE_FF=$NAME_FF-linux-s390x-7.0.0-$BUILD_FF

    # Guard Clause: Skip if exists in cache
    if [ -f "$CACHE_DIRECTORY/$PACKAGE_FF.tgz" ]; then
        printf -- "Package %s already exists. Skipping.\n" "$PACKAGE_FF"
        return 0
    fi

    printf -- "Start building %s .\n" "$PACKAGE_FF"
    cd $SOURCE_ROOT
    if [ ! -d fast_float ]; then
        git clone -b $VERSION_FF --depth 1 https://github.com/fastfloat/fast_float.git
    else
        echo "fast_float already exists, skipping clone"
    fi    
    cd fast_float
    
    mkdir -p build && cd build
    cmake .. -DCMAKE_INSTALL_PREFIX=$(pwd)/_build
    make install

    cd _build
    # Couchbase needs this CMake helper to find the headers during its own build
    cat <<EOF > CMakeLists.txt
FILE (COPY include DESTINATION "\${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "\${CMAKE_CURRENT_SOURCE_DIR}")
EOF

    # Standard packaging for s390x cache
    tar --format=gnu --owner=0 --group=0 -czvf $PACKAGE_FF.tgz ./*
    md5sum $PACKAGE_FF.tgz | cut -d' ' -f1 > $PACKAGE_FF.md5
    
    cp $PACKAGE_FF.* $CACHE_DIRECTORY

    printf -- "Finished building %s .\n" "$PACKAGE_FF"
}

function buildFuzzTest() {
    source "$PRESERVE_ENVARS"

    NAME_FUZZ=fuzztest
    VERSION_FUZZ=v2025-02-14
    BUILD_FUZZ=cb2
    PACKAGE_FUZZ="${NAME_FUZZ}-linux-s390x-${VERSION_FUZZ}-${BUILD_FUZZ}"

    # 1) Guard clause: skip if package already in cache
    if [ -f "$CACHE_DIRECTORY/${PACKAGE_FUZZ}.tgz" ]; then
        printf -- "Package %s already exists in cache. Skipping.\n" "$PACKAGE_FUZZ"
        return 0
    fi

    printf -- "Start building %s\n" "$PACKAGE_FUZZ"
    cd "$SOURCE_ROOT"

    # 2) Clone the **couchbasedeps** fork at the exact tag Couchbase expects
    if [ ! -d "fuzztest" ]; then
        git clone https://github.com/couchbasedeps/fuzztest.git
        cd fuzztest
        git checkout "${VERSION_FUZZ}"
    else
        cd fuzztest
        # Ensure we are on the expected tag
        git fetch --tags
        git checkout "${VERSION_FUZZ}"
    fi

    # 3) Configure & build (library-only; no tests/examples)
    rm -rf build
    mkdir build && cd build

    cmake .. \
      -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX="$PWD/_build" \
      -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
      -DCMAKE_CXX_STANDARD=17 \
      -DCMAKE_INSTALL_LIBDIR=lib \
      -DBUILD_TESTING=OFF

    make -j"$(nproc)"
    sudo make install

    # 4) Prepare cbdeps package layout from inside the install prefix
    cd _build

    # Write the cbdeps helper CMakeLists.txt
    sudo tee CMakeLists.txt >/dev/null <<'EOF'
FILE (COPY include DESTINATION "${CMAKE_INSTALL_PREFIX}")
FILE (COPY lib     DESTINATION "${CMAKE_INSTALL_PREFIX}")
SET_PROPERTY (GLOBAL APPEND PROPERTY CBDEPS_PREFIX_PATH "${CMAKE_CURRENT_SOURCE_DIR}")
EOF

    # Remove bundled gtest/gmock bits if present (ignore if missing)
    sudo rm -rf include/gmock include/gtest lib/libgtest* lib/libgmock*

    # 5) Create the tarball with **ONLY** include, lib, CMakeLists.txt at root
    sudo rm -f "${PACKAGE_FUZZ}.tgz" "${PACKAGE_FUZZ}.md5"
    sudo tar --format=gnu --owner=0 --group=0 -czvf "$PACKAGE_FUZZ.tgz" ./*

    # 6) Sanity-check tar contents (must NOT include share/, _build/, etc.)
    if tar tzf "${PACKAGE_FUZZ}.tgz" | egrep -q '^(share/|_build/|lib64/|lib/cmake/|lib/pkgconfig/)'; then
        echo "ERROR: Tarball contains unexpected top-level entries. Aborting."
        exit 1
    fi

    md5sum "${PACKAGE_FUZZ}.tgz" | cut -d' ' -f1 | sudo tee "${PACKAGE_FUZZ}.md5" >/dev/null

    # 7) Copy to Couchbase cbdeps cache
    sudo cp "${PACKAGE_FUZZ}.tgz" "${PACKAGE_FUZZ}.md5" "$CACHE_DIRECTORY"

    printf -- "Finished building %s\n" "$PACKAGE_FUZZ"
}

function buildCouchbase() {
    echo "export PATH=$SOURCE_ROOT/openssl-3.5.7/_build/bin:$PATH" >> $PRESERVE_ENVARS
    echo "export LD_LIBRARY_PATH=$SOURCE_ROOT/openssl-3.5.7/_build/lib:$LD_LIBRARY_PATH" >> $PRESERVE_ENVARS
    echo "export OPENSSL_ROOT_DIR=$SOURCE_ROOT/openssl-3.5.7/_build" >> $PRESERVE_ENVARS
    echo "export OPENSSL_CONF=$SOURCE_ROOT/openssl-3.5.7/_build/etc/openssl" >> $PRESERVE_ENVARS
    source $PRESERVE_ENVARS
    
    sudo ldconfig
    #To avoid openssl mismatch error
    if [ $ID$VERSION_ID == ubuntu22.04 ] || [ $ID$VERSION_ID == sles15.7 ]; then
        buildSSH
    fi
    set +e
    setGitGlobalConfig 

    mkdir -p $SOURCE_ROOT/couchbase
    cd $SOURCE_ROOT/couchbase
    repo init -u https://github.com/couchbase/manifest -m released/couchbase-server/$PACKAGE_VERSION.xml
    sed -i '45s|.*|<!-- & -->|' $SOURCE_ROOT/couchbase/.repo/manifests/released/couchbase-server/8.0.3.xml
    sed -i '52s|.*|<!-- & -->|' $SOURCE_ROOT/couchbase/.repo/manifests/released/couchbase-server/8.0.3.xml
    sed -i '86s|.*|<!-- & -->|' $SOURCE_ROOT/couchbase/.repo/manifests/released/couchbase-server/8.0.3.xml
	repo sync
    export LOCAL_ERL_INCLUDE="$SOURCE_ROOT/couchbase/build/tlm/deps/erlang.exploded/lib/erlang/usr/include"

    export CMAKE_OPTIONS="-DERL_NIF_INCLUDE_PATH=$LOCAL_ERL_INCLUDE"

    export CFLAGS="$CFLAGS -I$LOCAL_ERL_INCLUDE"
    export CXXFLAGS="$CXXFLAGS -I$LOCAL_ERL_INCLUDE"
    export ERL_CFLAGS="$ERL_CFLAGS -I$LOCAL_ERL_INCLUDE"
    wget $PATCH_URL/Build.sh.patch -P $SOURCE_ROOT/patch
    patch -s $SOURCE_ROOT/couchbase/Build.sh $SOURCE_ROOT/patch/Build.sh.patch
    # Dynamically locate and patch thp_linux.go for s390x Go type conversion
    THP_FILE=$(find $SOURCE_ROOT/couchbase -name "thp_linux.go" 2>/dev/null | head -n1)
    if [ -n "$THP_FILE" ] && [ -f "$THP_FILE" ]; then
       echo "Found THP file at: $THP_FILE"
       # Ensure 'unsafe' package is imported
       grep -q '"unsafe"' "$THP_FILE" || sed -i '/import (/a \	"unsafe"' "$THP_FILE"
       # Perform type conversion from []uint8 to []int8 for s390x
       sed -i 's/int8ToStr(uts.Release\[:\])/int8ToStr(\*(\*\[\]int8)(unsafe.Pointer(\&uts.Release)))/g' "$THP_FILE"
       echo "Successfully patched $THP_FILE"
    else
       echo "ERROR: Could not find thp_linux.go in $SOURCE_ROOT/couchbase"
    fi

    sudo git config --system --add safe.directory '*'

    cd $SOURCE_ROOT/couchbase/tlm
    wget "${PATCH_URL}"/tlm.diff
    git apply tlm.diff


    cd $SOURCE_ROOT/couchbase/kv_engine
    wget "${PATCH_URL}"/kv_engine.diff
    git apply kv_engine.diff

    cd $SOURCE_ROOT/couchbase/platform
    wget "${PATCH_URL}"/platform.diff
    git apply platform.diff

    # add s390x to supported arches by replacing aarch64
    sed -i '272s/aarch64/s390x/g' $SOURCE_ROOT/couchbase/forestdb/src/arch.h

    OPTIONS=""
    if [[ "$HAS_PREFIX" == "true" ]]; then
        OPTIONS+=" -DCMAKE_INSTALL_PREFIX=$CB_PREFIX"
    elif [[ $DISTRO != ubuntu* ]]; then
        OPTIONS+=" -DGIT_EXECUTABLE=/usr/bin/git"
    fi

    cd $SOURCE_ROOT/couchbase/
    sudo ldconfig /usr/local/lib64 /usr/local/lib
    sed -i '519s/^/#/' $SOURCE_ROOT/couchbase/tlm/CMakeLists.txt
    sed -i '520s/^/#/' $SOURCE_ROOT/couchbase/tlm/CMakeLists.txt
    sudo cp tlm/CMakeLists.txt CMakeLists.txt


    # build verion
    CMAKE_EXTRA_FLAGS="$OPTIONS $CMAKE_OPTIONS -DPRODUCT_VERSION=8.0.3 -DBUILD_NUMBER=1000 -DCB_PRODUCTION_BUILD=OFF"
    cd $SOURCE_ROOT/couchbase/

    if [[ $DISTRO == ubuntu* ]]; then
        LD_LIBRARY_PATH=$CB_PREFIX/lib:$LD_LIBRARY_PATH CC=$CC CXX=$CXX EXTRA_CMAKE_OPTIONS="$CMAKE_EXTRA_FLAGS" ./Build.sh everything -j4
    else
        LD_LIBRARY_PATH=$LD_LIBRARY_PATH CC=$CC CXX=$CXX EXTRA_CMAKE_OPTIONS="$CMAKE_EXTRA_FLAGS" ./Build.sh everything -j4
    fi
}    

function runTest() {
  set +e
  cd $SOURCE_ROOT/couchbase/build
  if [[ "$TESTS" == "true" ]]; then
    printf -- '\nRunning Couchbase tests...\n'
    sudo ctest --timeout 1000
  fi
  set -e
}

# Print the usage message
function printHelp() {
  echo
  echo "Usage: "
  echo "bash build_couchbase.sh [-y install-without-confirmation] [-t install-with-tests] [-p <install_prefix>]"
  echo
}

function main() {
    printf -- "Start Distro specific preperation for %s\n" "$ID$VERSION_ID"
    case $ID$VERSION_ID in

    rhel8.10)
        prepareRHEL8
        ;;

    rhel9.6 | rhel9.8)
        prepareRHEL9
        ;;

    sles15.7)
        prepareSUSE15
        ;;

    ubuntu22.04)
        prepareUB22
        ;;

    ubuntu24.04)
        prepareUB24
        ;;

    *)
        printf -- "%s is not supported \n" "$ID$VERSION_ID"
        exit 1
        ;;
    esac
    if [[ $DISTRO == ubuntu* ]]; then
        export SSL_CERT_FILE=/etc/ssl/certs/ca-certificates.crt
        export SSL_CERT_DIR=/etc/ssl/certs/
    elif [[ $DISTRO == rhel* ]]; then
        export SSL_CERT_FILE=/etc/pki/tls/certs/ca-bundle.crt
        python3 -m pip install "httplib2<0.30.0" PySocks --user
    else
        python3 -m pip install "httplib2<0.30.0" --user
        export SSL_CERT_FILE=/etc/ssl/ca-bundle.pem
    fi
    printf -- "Building dependencies from source.\n"
    installGo
    echo "export GOPATH=$(go env GOPATH)"
    installCmake
    installRepoTool
    installGflags
    buildBenchmark
    buildBoost
    buildCbpy
    buildCurl
    buildDconvertion
    buildErlang
    buildFbuf
    buildFmt
    buildSnappy
    buildOssl
    buildLibevent
    buildGlog
    buildZstd
    buildFolly
    buildGtest
    buildZlib
    buildGrpc
    buildJemalloc_noprefix
    buildJson
    buildLiburing
    buildLibuv
    buildLz4
    buildNumctl
    buildPcre
    buildPrometheus
    buildPromcpp
    buildProtoc
    buildSpdlog
    buildLibsodium
    buildFAISS
    buildSimdutf
    buildV8
    buildAWSSDK
    buildFastFloat
    buildFuzzTest
    printf -- "Finished Building dependencies from source.\n"

    printf -- "Building couchbase.\n"
    buildCouchbase

    runTest

    printf -- '\nRun following command to run couchbase server.\n'
    printf -- "\n    sudo $CB_PREFIX/bin/couchbase-server --start\n"
    printf -- '\nThe Couchbase UI can be viewed at http://hostname:8091\n'
    printf -- '\nFor more help visit https://docs.couchbase.com/home/server.html \n'
}

function printSystemDetails() {
  printf -- 'SYSTEM DETAILS\n'
  cat "/etc/os-release"
  cat /proc/version
  printf -- "\nDetected %s \n"  "$PRETTY_NAME"
  printf -- "Request details : PACKAGE NAME= %s , VERSION= %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION"
}

while getopts "h?dytp:" opt; do
  case "$opt" in
    h | \?)
    printHelp
    exit 0
    ;;
    t)
    TESTS="true"
    ;;
    p)
    HAS_PREFIX="true"
    CB_PREFIX=${OPTARG}
    ;;
  esac
done

printSystemDetails  |&  tee -a "$LOG_FILE"
# main workflow process
main  |&  tee -a "$LOG_FILE"
