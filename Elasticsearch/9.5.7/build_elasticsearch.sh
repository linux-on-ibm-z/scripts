#!/bin/bash
# ©  Copyright IBM Corporation 2026.
# LICENSE: Apache License, Version 2.0 (http://www.apache.org/licenses/LICENSE-2.0)
#
# Instructions:
# Download build script: wget https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Elasticsearch/9.5.7/build_elasticsearch.sh
# Execute build script: bash build_elasticsearch.sh    (provide -h for help)
#
USER_IN_GROUP_DOCKER=$(id -nGz $USER | tr '\0' '\n' | grep '^docker$' | wc -l)
set -e -o pipefail

PACKAGE_NAME="elasticsearch"
PACKAGE_VERSION="9.5.7"
SOURCE_ROOT="$(pwd)"
PATCH_URL="https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Elasticsearch/${PACKAGE_VERSION}/patch"
ES_REPO_URL="https://github.com/elastic/elasticsearch"
ML_CPP_REPO_URL="${ML_CPP_REPO_URL:-https://github.com/elastic/ml-cpp}"
ML_CPP_REF="${ML_CPP_REF:-v${PACKAGE_VERSION}}"
ML_CPP_REPO="${ML_CPP_REPO:-/tmp/mlcpp-ivy}"
ML_CPP_PATCH_URL_BASE="${ML_CPP_PATCH_URL_BASE:-https://raw.githubusercontent.com/linux-on-ibm-z/scripts/master/Elasticsearch/${PACKAGE_VERSION}/patch}"
ML_CPP_PATCH_URL="${ML_CPP_PATCH_URL:-${ML_CPP_PATCH_URL_BASE}/ml-cpp.patch}"
ML_CPP_PATCH_DIR="${ML_CPP_PATCH_DIR:-$SOURCE_ROOT/ml-cpp-patches}"
PATCH_DIR="$ML_CPP_PATCH_DIR"
DEBIAN_DOCKER_IMAGE="${DEBIAN_DOCKER_IMAGE:-debian:trixie-slim}"
UBUNTU_DOCKER_IMAGE="${UBUNTU_DOCKER_IMAGE:-public.ecr.aws/docker/library/ubuntu:24.04}"
GOLANG_DOCKER_IMAGE="${GOLANG_DOCKER_IMAGE:-public.ecr.aws/docker/library/golang:1.24-alpine}"
DOCKER_BUILD_NETWORK_OPTS="${DOCKER_BUILD_NETWORK_OPTS:---network=host}"
ML_CPP_GRADLE_OPTS=""
ML_CPP_SOURCE_DIR="${ML_CPP_SOURCE_DIR:-$SOURCE_ROOT/ml-cpp}"
LOG_FILE="$SOURCE_ROOT/logs/${PACKAGE_NAME}-${PACKAGE_VERSION}-$(date +"%F-%T").log"
JAVA_PROVIDED="Temurin21"
NON_ROOT_USER="$(whoami)"
FORCE="false"
BUILD_ENV="$HOME/setenv.sh"
CPU_NUM="$(grep -c ^processor /proc/cpuinfo)"
export DOCKER_BUILDKIT="${DOCKER_BUILDKIT:-0}"
ES9_EXCLUDED_TASKS=(
    ":benchmarks:test"
    ":libs:cli-terminal:compileMain22Java"
    ":libs:foreign-adapter:compileMain22Java"
    ":libs:foreign-library:processor:test"
    ":libs:entitlement:compileMain25Java"
    ":libs:entitlement:compileMain26Java"
    ":libs:entitlement:compileMain27Java"
    ":libs:entitlement:qa:entitlement-test-plugin:compileMain25Java"
    ":libs:entitlement:qa:entitlement-test-plugin:compileMain26Java"
    ":libs:entitlement:qa:entitlement-test-plugin:compileMain27Java"
)
ES9_OPTS=""
BUILD_TAR_ONLY="false"

trap cleanup 0 1 2 ERR

if [ ! -d "$SOURCE_ROOT/logs/" ]; then
    mkdir -p "$SOURCE_ROOT/logs/"
fi

if [ -f "/etc/os-release" ]; then
    source "/etc/os-release"
fi

DISTRO="$ID-$VERSION_ID"
LOG_FILE="$SOURCE_ROOT/logs/${PACKAGE_NAME}-${PACKAGE_VERSION}-${DISTRO}-$(date +"%F-%T").log"

function prepare() {
    if command -v "sudo" >/dev/null; then
        printf -- 'Sudo : Yes\n' >>"$LOG_FILE"
    else
        printf -- 'Sudo : No \n' >>"$LOG_FILE"
        printf -- 'Install sudo from repository using apt, yum or zypper based on your distro. \n'
        exit 1
    fi

    if command -v "docker" >/dev/null; then
        printf -- 'Docker : Yes\n' |& tee -a "${LOG_FILE}"
    else
        printf -- 'Docker : No \n' |& tee -a "${LOG_FILE}"
        printf -- 'Please install Docker based on your distro. \n' |& tee -a "${LOG_FILE}"
        exit 1
    fi

    local have_docker_compose="false"
    if docker compose version >/dev/null 2>&1; then
        have_docker_compose="true"
    fi
    if [[ $have_docker_compose == "true" ]]; then
        printf -- 'Docker Compose : Yes\n' |& tee -a "${LOG_FILE}"
    elif [[ $have_docker_compose == "skip" ]]; then
        printf -- 'Docker Compose : Not Available\n' |& tee -a "${LOG_FILE}"
        printf -- 'This platform does not provide a recent Docker Compose plugin required to run some integration tests. \n' |& tee -a "${LOG_FILE}"
        printf -- 'Tests that require Docker Compose will be skipped. \n' |& tee -a "${LOG_FILE}"
    else
        printf -- 'Docker Compose : Not Installed \n' |& tee -a "${LOG_FILE}"
        printf -- 'The Docker Compose plugin is required to run some integration tests. \n' |& tee -a "${LOG_FILE}"
        printf -- 'Tests that require Docker Compose will be skipped. \n' |& tee -a "${LOG_FILE}"
    fi

    if [[ "$USER_IN_GROUP_DOCKER" == "1" ]]; then
        printf -- "User %s belongs to group docker\n" "$USER" |& tee -a "${LOG_FILE}"
    else
        printf -- "Please ensure User %s belongs to group docker.\n" "$USER" |& tee -a "${LOG_FILE}"
        exit 1
    fi

    if [[ "$FORCE" == "true" ]]; then
        printf -- 'Force attribute provided hence continuing with install without confirmation message\n' |& tee -a "$LOG_FILE"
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

    # zero out
    true > "$BUILD_ENV"
}

function cleanup() {
    rm -rf "${SOURCE_ROOT}/jdk.tar.gz"
    rm -rf "${SOURCE_ROOT}/v1.5.7.tar.gz"
    rm -rf "${SOURCE_ROOT}/jansi"
    rm -rf "${SOURCE_ROOT}/jansi-jar"
    rm -rf "${SOURCE_ROOT}/jdk25.tar.gz"
    rm -rf "${SOURCE_ROOT}/ml-cpp.patch"
    rm -rf "${SOURCE_ROOT}/arrow-jni"
    rm -rf "$ML_CPP_PATCH_DIR"
    printf -- '\nCleaned up the artifacts.\n' >>"$LOG_FILE"
}

function getJavaUrl() {
    local jruntime=$1
    local jdist=$2
    case "${jruntime}" in
    "Temurin21")
                echo "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-${jdist}_s390x_linux_hotspot_21.0.13.1_2.tar.gz"
	    ;;
    esac
}

function installJava() {
    printf -- "Download and install Java \n"
    cd "$SOURCE_ROOT"
    if [ -d "/opt/java" ]; then sudo rm -Rf /opt/java; fi
    if [[ $JAVA_PROVIDED =~ ^Temurin ]]; then
        sudo mkdir -p /opt/java/jdk
        curl -SL -o jdk.tar.gz "$(getJavaUrl $JAVA_PROVIDED jdk)"
        sudo tar -zxf jdk.tar.gz -C /opt/java/jdk --strip-components 1
        sudo update-alternatives --install "/usr/bin/java" "java" "/opt/java/jdk/bin/java" 40
        sudo update-alternatives --install "/usr/bin/javac" "javac" "/opt/java/jdk/bin/javac" 40
        sudo update-alternatives --set java "/opt/java/jdk/bin/java"
        sudo update-alternatives --set javac "/opt/java/jdk/bin/javac"
        export ES_JAVA_HOME=/opt/java/jdk

        # 9.5.x compiles :libs:foreign-library:processor with a Java 25 toolchain
        sudo mkdir -p /opt/java/jdk25
        curl -SL -o jdk25.tar.gz "https://github.com/adoptium/temurin25-binaries/releases/download/jdk-25.0.5.1%2B2/OpenJDK25U-jdk_s390x_linux_hotspot_25.0.5.1_2.tar.gz"
        sudo tar -zxf jdk25.tar.gz -C /opt/java/jdk25 --strip-components 1
        /opt/java/jdk25/bin/java -version

        # Elasticsearch gradle.properties disables toolchain auto-detect/auto-download,
        # so the JDKs must be listed explicitly in GRADLE_USER_HOME/gradle.properties
        mkdir -p "$SOURCE_ROOT/.gradle"
        {
            printf -- 'org.gradle.java.installations.paths=/opt/java/jdk,/opt/java/jdk25\n'
            printf -- 'org.gradle.java.installations.auto-download=false\n'
            printf -- 'org.gradle.daemon=true\n'
            printf -- 'org.gradle.jvmargs=-Xmx4g -XX:+HeapDumpOnOutOfMemoryError\n'
        } > "$SOURCE_ROOT/.gradle/gradle.properties"
    else
        printf "%s is not supported, Please use valid java {Temurin21} only\n" "$JAVA_PROVIDED"
        exit 1
    fi
}

function mlCppRepoPath() {
    if [[ "$ML_CPP_REPO" == file://* ]]; then
        printf -- '%s' "${ML_CPP_REPO#file://}"
    elif [[ "$ML_CPP_REPO" == http://* || "$ML_CPP_REPO" == https://* ]]; then
        printf -- ''
    else
        printf -- '%s' "$ML_CPP_REPO"
    fi
}

function mlCppRepoUrl() {
    if [[ "$ML_CPP_REPO" == file://* || "$ML_CPP_REPO" == http://* || "$ML_CPP_REPO" == https://* ]]; then
        printf -- '%s' "$ML_CPP_REPO"
    else
        printf -- 'file://%s' "$ML_CPP_REPO"
    fi
}

function configureEs9GradleOpts() {
    local task
    local opts=()

    for task in "${ES9_EXCLUDED_TASKS[@]}"; do
        if ./gradlew -q help --task "$task" >/dev/null 2>&1; then
            opts+=("-x" "$task")
        else
            printf -- 'Skipping missing Gradle excluded task: %s\n' "$task" |& tee -a "$LOG_FILE"
        fi
    done

    ES9_OPTS="${opts[*]}"
}

function applyMlCppPatch() {
    local patch_file="$SOURCE_ROOT/ml-cpp.patch" build_script_rel="s390x/build_ml_cpp.sh" build_script="$ML_CPP_SOURCE_DIR/s390x/build_ml_cpp.sh"

    cd "$ML_CPP_SOURCE_DIR"
    mkdir -p "$ML_CPP_PATCH_DIR"
    curl -sSL "$ML_CPP_PATCH_URL" -o "$patch_file"
    if git apply --check "$patch_file" >/dev/null 2>&1; then
        git apply "$patch_file"
    elif git apply --reverse --check "$patch_file" >/dev/null 2>&1; then
        printf -- 'ml-cpp s390x patch is already applied.\n' |& tee -a "$LOG_FILE"
    elif [[ -f "$build_script" ]]; then
        printf -- 'ml-cpp s390x build script already exists; treating ml-cpp source as patched.\n' |& tee -a "$LOG_FILE"
    else
        printf -- 'Unable to apply ml-cpp s390x patch.\n' |& tee -a "$LOG_FILE"
        exit 1
    fi
    chmod +x "$build_script"
}

function ensureMlCppBuildScript() {
    if [[ -d "$ML_CPP_SOURCE_DIR/.git" ]]; then
        printf -- 'Using existing ml-cpp source at %s\n' "$ML_CPP_SOURCE_DIR" |& tee -a "$LOG_FILE"
    else
        printf -- 'Downloading ml-cpp. Please wait.\n' |& tee -a "$LOG_FILE"
        rm -rf "$ML_CPP_SOURCE_DIR"
        git clone --depth 1 -b "$ML_CPP_REF" "$ML_CPP_REPO_URL" "$ML_CPP_SOURCE_DIR"
    fi
    applyMlCppPatch
}

function configureMlCppRepo() {
    local ml_cpp_repo_url

    ml_cpp_repo_url="$(mlCppRepoUrl)"
    ML_CPP_GRADLE_OPTS="-Dbuild.ml_cpp.repo=$ml_cpp_repo_url"
    export ML_CPP_REPO ML_CPP_GRADLE_OPTS
    grep -q "ML_CPP_REPO" "$BUILD_ENV" || printf -- "export ML_CPP_REPO=%q\n" "$ML_CPP_REPO" >> "$BUILD_ENV"
    grep -q "ML_CPP_GRADLE_OPTS" "$BUILD_ENV" || printf -- "export ML_CPP_GRADLE_OPTS=%q\n" "$ML_CPP_GRADLE_OPTS" >> "$BUILD_ENV"
    printf -- "Using ml-cpp Ivy repository: %s\n" "$ml_cpp_repo_url" |& tee -a "$LOG_FILE"
}

function installMlCppPythonBuildDependencies() {
    local python_bin="${PYTHON_BIN:-python3}"
    local pip_user_opts=(--user)

    if ! command -v "$python_bin" >/dev/null 2>&1; then
        printf -- 'Python binary %s was not found; ml-cpp build may fail.\n' "$python_bin" |& tee -a "$LOG_FILE"
        return
    fi

    if ! "$python_bin" -m pip --version >/dev/null 2>&1; then
        printf -- 'pip for %s was not found; ml-cpp build may install pip later.\n' "$python_bin" |& tee -a "$LOG_FILE"
        return
    fi

    "$python_bin" -m pip install --help | grep -q -- '--break-system-packages' && pip_user_opts+=(--break-system-packages)
    "$python_bin" -m pip install "${pip_user_opts[@]}" --upgrade pip setuptools wheel cython 'scikit-build<0.18' |& tee -a "$LOG_FILE"
    "$python_bin" -m pip install "${pip_user_opts[@]}" pyyaml typing_extensions numpy ninja cmake cffi sympy networkx jinja2 fsspec filelock cython |& tee -a "$LOG_FILE"
    export PATH="$HOME/.local/bin:$PATH"
}

function buildMlCpp() {
    if [[ -z "$(mlCppRepoPath)" ]]; then
        printf -- 'Using remote ml-cpp Ivy repository: %s\n' "$(mlCppRepoUrl)" |& tee -a "$LOG_FILE"
        configureMlCppRepo
        return
    fi

    installMlCppPythonBuildDependencies
    ensureMlCppBuildScript
    export PACKAGE_VERSION SOURCE_ROOT PATCH_URL PATCH_DIR ML_CPP_PATCH_URL ML_CPP_PATCH_URL_BASE ML_CPP_PATCH_DIR LOG_FILE BUILD_ENV
    export ML_CPP_REPO_URL ML_CPP_REF ML_CPP_REPO ML_CPP_SOURCE_DIR
    [[ -n "${PYTHON_BIN:-}" ]] && export PYTHON_BIN
    [[ -n "${CMAKE_C_COMPILER:-}" ]] && export CMAKE_C_COMPILER
    [[ -n "${CMAKE_CXX_COMPILER:-}" ]] && export CMAKE_CXX_COMPILER
    bash "$ML_CPP_SOURCE_DIR/s390x/build_ml_cpp.sh"
    configureMlCppRepo
}

function createS390xGradleFile() {
    local dist_subdir="$1"
    local dist_dir="$SOURCE_ROOT/elasticsearch/distribution/${dist_subdir}"
    mkdir -p "$dist_dir"
    echo '
        // This file is intentionally blank. All configuration of the
        // export is done in the parent project.
        ' > "${dist_dir}/build.gradle"
}

function configureMlControllerLibraryPath() {
    local controller_dir="/usr/share/elasticsearch/modules/x-pack-ml/platform/linux-s390x/bin"
    local controller="$controller_dir/controller"
    local controller_bin="$controller_dir/controller.bin"

    if [[ ! -f "$controller" && ! -f "$controller_bin" ]]; then
        return 0
    fi

    if [[ ! -f "$controller_bin" ]]; then
        sudo mv "$controller" "$controller_bin"
    fi

    sudo tee "$controller" >/dev/null <<'EOF'
#!/bin/bash
DIR="$(cd "$(dirname "$0")" && pwd)"
export LD_LIBRARY_PATH="$DIR/../lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
exec -a controller "$DIR/controller.bin" "$@"
EOF
    sudo chmod 0755 "$controller" "$controller_bin"
}

# Rust toolchain, parquet-rs native library and Arrow C Data JNI library for :x-pack:plugin:esql-datasource-parquet-rs:test
function buildParquetRsNativeSupport() {
    local pq_dir="$SOURCE_ROOT/elasticsearch/x-pack/plugin/esql-datasource-parquet-rs"
    local jni_work="$SOURCE_ROOT/arrow-jni"

    # native/Cargo.toml uses edition 2024 (Rust >= 1.85); rustup installs the current stable release
    if ! command -v cargo >/dev/null 2>&1 && [[ ! -x "$HOME/.cargo/bin/cargo" ]]; then
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal
    fi
    source "$HOME/.cargo/env"
    rustc --version
    cargo --version
    grep -q ".cargo/env" "$BUILD_ENV" || printf -- '. "$HOME/.cargo/env"\n' >> "$BUILD_ENV"
    grep -q "NATIVE_BUILD" "$BUILD_ENV" || printf -- 'export NATIVE_BUILD=local\n' >> "$BUILD_ENV"

    # libesql_parquet_rs.so for s390x; Gradle's cargoBuild task reuses native/target when NATIVE_BUILD=local
    cd "$pq_dir/native"
    CARGO_BUILD_JOBS="${CARGO_BUILD_JOBS:-2}" cargo build --release --locked

    # arrow-c-data:18.3.0 ships no s390x JNI library, so build libarrow_cdata_jni.so from apache/arrow-java
    rm -rf "$jni_work"
    mkdir -p "$jni_work/hdr" "$jni_work/cls"
    cd "$jni_work"
    git clone --depth 1 -b v18.3.0 https://github.com/apache/arrow-java.git
    cd arrow-java/c
    "$ES_JAVA_HOME/bin/javac" -h "$jni_work/hdr" -d "$jni_work/cls" \
        src/main/java/org/apache/arrow/c/jni/CDataJniException.java \
        src/main/java/org/apache/arrow/c/jni/JniLoader.java \
        src/main/java/org/apache/arrow/c/jni/JniWrapper.java \
        src/main/java/org/apache/arrow/c/jni/PrivateData.java
    g++ -O2 -fPIC -shared -std=c++17 -I"$jni_work/hdr" -I src/main/cpp -I "$ES_JAVA_HOME/include" -I "$ES_JAVA_HOME/include/linux" \
        src/main/cpp/jni_wrapper.cc -o "$jni_work/libarrow_cdata_jni.so"
    # JniLoader reads arrow_cdata_jni/<arch>/libarrow_cdata_jni.so from the classpath; this covers the unit tests only
    mkdir -p "$pq_dir/src/test/resources/arrow_cdata_jni/s390x"
    cp "$jni_work/libarrow_cdata_jni.so" "$pq_dir/src/test/resources/arrow_cdata_jni/s390x/"
}

function configureAndInstall() {
    printf -- '\nConfiguration and Installation started \n'
    # Install Java
    installJava

    export LANG="en_US.UTF-8"
    # RHEL containers may only provide C.utf8. If the requested locale is missing, the JVM falls back to ASCII
    # (sun.jnu.encoding=ANSI_X3.4-1968) and Gradle fails on non-ASCII test report file names.
    if [[ "$DISTRO" == rhel-* ]] && ! locale -a 2>/dev/null | grep -qiE '^en_US\.utf-?8$'; then
        export LANG="C.utf8"
        export LC_ALL="C.utf8"
        printf -- "export LC_ALL=%s\n" "$LC_ALL" >> "$BUILD_ENV"
    fi
    export JAVA_HOME=$ES_JAVA_HOME
    printf -- "export LANG="en_US.UTF-8"\n" >> "$BUILD_ENV"
    printf -- "export ES_JAVA_HOME=$ES_JAVA_HOME\n" >> "$BUILD_ENV"
    printf -- "export JAVA_HOME=$JAVA_HOME\n" >> "$BUILD_ENV"

    export PATH=$ES_JAVA_HOME/bin:$PATH
    printf -- "export PATH=$PATH\n" >> "$BUILD_ENV"
    java -version
    printf -- "Installation of %s is successful\n" "$JAVA_PROVIDED"
    buildMlCpp

    # Build JANSI v2.4.3 for auto-generation of credentials for the elastic user
    cd "$SOURCE_ROOT"
    rm -rf "$SOURCE_ROOT/jansi" "$SOURCE_ROOT/jansi-jar"
    git clone -b jansi-2.4.3 https://github.com/fusesource/jansi.git
    cd jansi
    C_INCLUDE_PATH="${ES_JAVA_HOME}/include/linux${C_INCLUDE_PATH:+:${C_INCLUDE_PATH}}" make clean-native native OS_NAME=Linux OS_ARCH=s390x

    mkdir -p "$SOURCE_ROOT"/jansi-jar
    cd "$SOURCE_ROOT"/jansi-jar
    wget https://repo1.maven.org/maven2/org/fusesource/jansi/jansi/2.4.3/jansi-2.4.3.jar
    jar xvf jansi-2.4.3.jar
    cd org/fusesource/jansi/internal/native/Linux
    mkdir s390x
    cp "$SOURCE_ROOT"/jansi/target/native-Linux-s390x/libjansi.so s390x/
    cd "$SOURCE_ROOT"/jansi-jar
    jar cvf jansi-2.4.3.jar .

    mkdir -p "$SOURCE_ROOT"/.gradle/caches/modules-2/files-2.1/org.fusesource.jansi/jansi/2.4.3/c8dc6e80d4ff74b0ece025cf7efa583c49cecf70/
    cp jansi-2.4.3.jar "$SOURCE_ROOT"/.gradle/caches/modules-2/files-2.1/org.fusesource.jansi/jansi/2.4.3/c8dc6e80d4ff74b0ece025cf7efa583c49cecf70/
    sha256=$(sha256sum jansi-2.4.3.jar | awk '{print $1}')

    if [[ $BUILD_TAR_ONLY != "true" ]]; then
        # Build osixia/light-baseimage image for osixia/openldap
        cd "$SOURCE_ROOT"
        rm -rf "$SOURCE_ROOT/docker-light-baseimage"
        git clone -b v1.3.2 https://github.com/osixia/docker-light-baseimage.git
        cd docker-light-baseimage/
        curl -sSL "${PATCH_URL}/docker-light-baseimage.patch" | git apply -
        make build

        # Build osixia/openldap image for openldap-fixture:1.1
        cd "$SOURCE_ROOT"
        rm -rf "$SOURCE_ROOT/docker-openldap"
        git clone -b v1.5.0 https://github.com/osixia/docker-openldap.git
        cd docker-openldap/
        curl -sSL "${PATCH_URL}/docker-openldap.patch" | git apply -
        make build
    fi

    # Build ZSTD v1.5.7 for starting Elasticsearch server
    cd "$SOURCE_ROOT"
    ZSTD_VERSION=1.5.7
    rm -rf "$SOURCE_ROOT/zstd-$ZSTD_VERSION" "$SOURCE_ROOT/v$ZSTD_VERSION.tar.gz" "$SOURCE_ROOT/zstd-native-dep"
    wget https://github.com/facebook/zstd/archive/refs/tags/v$ZSTD_VERSION.tar.gz
    tar -xzvf v$ZSTD_VERSION.tar.gz
    cd zstd-$ZSTD_VERSION
    # Compile libzstd.so library from source
    make -j$(nproc) lib
    make DESTDIR=$(pwd)/_build install

    cd "$SOURCE_ROOT"
    # Download and configure ElasticSearch
    printf -- 'Downloading Elasticsearch. Please wait.\n'
    rm -rf "$SOURCE_ROOT/elasticsearch"
    git clone --depth 1 -b v$PACKAGE_VERSION $ES_REPO_URL
    cd "$SOURCE_ROOT/elasticsearch"

    # Apply patch
    curl -sSL "${PATCH_URL}/elasticsearch.patch" | git apply -

    mkdir -p "$SOURCE_ROOT/elasticsearch/libs/"
    cp -r "$SOURCE_ROOT/zstd-$ZSTD_VERSION/_build/usr/local/lib/" "$SOURCE_ROOT/elasticsearch/libs/zstd/"
    export LD_LIBRARY_PATH=$SOURCE_ROOT/elasticsearch/libs/zstd/${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}
    sudo ldconfig

    # Add libzstd.so object file to native libraries via zstd-1.5.7-linux-s390x.jar file
    cd "$SOURCE_ROOT"
    mkdir -p "$SOURCE_ROOT/zstd-native-dep/artifacts/linux-s390x/"
    cp "$SOURCE_ROOT/zstd-$ZSTD_VERSION/lib/libzstd.so" "$SOURCE_ROOT/zstd-$ZSTD_VERSION/LICENSE" "$SOURCE_ROOT/zstd-native-dep/artifacts/linux-s390x/"
    jar --create --no-manifest --file "$SOURCE_ROOT/zstd-native-dep/zstd-1.5.7-linux-s390x.jar" -C "$SOURCE_ROOT/zstd-native-dep/artifacts/" .
    # libs/native/libraries/build.gradle (patched) picks up $SOURCE_ROOT/zstd-native-dep via ../zstd-native-dep

    # replace sha256sum of s390x jansi-2.4.3.jar (9.5.7 verification-metadata.xml uses ec168cf3...)
    sed -i -e 's|6cd91991323dd7b2fb28ca93d7ac12af5a86a2f53279e2b35827b30313fd0b9f|'"${sha256}"'|g' \
        -e 's|616491ff68183f90e145b68874627742d796572dbfe4d8dfe64bac22a27864cb|'"${sha256}"'|g' \
        -e 's|ec168cf31c4c3849348dfff7a04e90170615f7784f1255ee6747b98a854c04c5|'"${sha256}"'|g' \
        "${SOURCE_ROOT}/elasticsearch/gradle/verification-metadata.xml"

    createS390xGradleFile "packages/s390x-rpm"
    createS390xGradleFile "packages/s390x-deb"
    createS390xGradleFile "archives/linux-s390x-tar"
    createS390xGradleFile "docker/docker-s390x-export"

    if [[ $BUILD_TAR_ONLY != "true" ]]; then
        buildParquetRsNativeSupport

        # build openldap-fixture image for :x-pack:qa:openldap-tests:test
        cd "$SOURCE_ROOT/elasticsearch/x-pack/test/idp-fixture/src/main/resources/openldap/"
        docker build ${DOCKER_BUILD_NETWORK_OPTS} -f Dockerfile -t docker.elastic.co/elasticsearch-dev/openldap-fixture:1.1 .

        # build es-smb-fixture image for :x-pack:qa:third-party:active-directory:test
        cd "$SOURCE_ROOT/elasticsearch/x-pack/test/smb-fixture/src/main/resources"
        docker build ${DOCKER_BUILD_NETWORK_OPTS} -f Dockerfile -t docker.elastic.co/elasticsearch-dev/es-smb-fixture:1.0 .

        # build minio image for :modules:repository-s3:qa:third-party:test
        # 9.5.7 MinioTestContainer pulls chainguard/minio:latest, which has no s390x manifest,
        # so the locally built image is also tagged with that name.
        cd "$SOURCE_ROOT"
        rm -rf "$SOURCE_ROOT/minio"
        mkdir -p "minio"
        cd "minio"
        wget "https://raw.githubusercontent.com/linux-on-ibm-z/dockerfile-examples/1297255f6d0b235c23b5eae2644fdd65584199a6/Minio/Dockerfile"
        sed -i 's|COPY --from=build /go/bin/curl\* /usr/bin/|COPY --from=build /usr/bin/curl* /usr/bin/|' Dockerfile
        sed -i '/ENV CGO_ENABLED=0/a ENV GODEBUG=http2client=0' Dockerfile
        docker build ${DOCKER_BUILD_NETWORK_OPTS} --build-arg TARGETARCH=s390x --build-arg RELEASE="RELEASE.2025-09-07T16-13-09Z" --build-arg MC_RELEASE="RELEASE.2025-08-13T08-35-41Z" -t minio/minio:RELEASE.2025-09-07T16-13-09Z -t chainguard/minio:latest --platform=linux/s390x .
    fi

    cd "$SOURCE_ROOT/elasticsearch"

    # Building Elasticsearch
    printf -- 'Building Elasticsearch \n'
    printf -- 'Build might take some time. Sit back and relax\n'
    export GRADLE_USER_HOME=$SOURCE_ROOT/.gradle
    export LOCAL_VEC_BINARY_OS="${LOCAL_VEC_BINARY_OS:-linux-s390x}"
    # skips the libs/parquet-rs (es-parquet-rs) download only; the esql-datasource-parquet-rs plugin library is built by buildParquetRsNativeSupport
    export LOCAL_PQRS_BINARY="${LOCAL_PQRS_BINARY:-linux-s390x}"
    ./gradlew --stop >/dev/null 2>&1 || true
    configureEs9GradleOpts
    printf -- "export GRADLE_USER_HOME=$GRADLE_USER_HOME\n" >> "$BUILD_ENV"
    printf -- "export LOCAL_VEC_BINARY_OS=$LOCAL_VEC_BINARY_OS\n" >> "$BUILD_ENV"
    printf -- "export LOCAL_PQRS_BINARY=$LOCAL_PQRS_BINARY\n" >> "$BUILD_ENV"
    printf -- "export ES9_OPTS=\"$ES9_OPTS\"\n" >> "$BUILD_ENV"

    ./gradlew :distribution:archives:linux-s390x-tar:assemble $ES9_OPTS $ML_CPP_GRADLE_OPTS --max-workers="$CPU_NUM" --parallel | tee "$LOG_FILE"

    # Verifying Elasticsearch installation
    if grep -q "BUILD FAILED" "$LOG_FILE"; then
        printf -- '\nBuild failed due to some unknown issues.\n'
        exit 1
    fi

    printf -- 'Built Elasticsearch successfully. \n\n'

    if [[ $BUILD_TAR_ONLY == "true" ]]; then
        echo "User requested to build tar distribution only. Exiting..."
        exit 0
    fi

    printf -- 'Creating distributions as deb, rpm and docker: \n\n'
    ./gradlew :distribution:packages:s390x-deb:assemble $ES9_OPTS $ML_CPP_GRADLE_OPTS
    printf -- 'Created deb distribution. \n\n'
    ./gradlew :distribution:packages:s390x-rpm:assemble $ES9_OPTS $ML_CPP_GRADLE_OPTS
    printf -- 'Created rpm distribution. \n\n'
    ./gradlew distribution:docker:docker-s390x-export:exports390xDockerImage $ES9_OPTS $ML_CPP_GRADLE_OPTS
    printf -- 'Created docker distribution. \n\n'

    printf -- "\n\nInstalling Elasticsearch\n"

    cd "${SOURCE_ROOT}/elasticsearch"
    sudo mkdir /usr/share/elasticsearch
    sudo tar -xzf distribution/archives/linux-s390x-tar/build/distributions/elasticsearch-"${PACKAGE_VERSION}"-SNAPSHOT-linux-s390x.tar.gz -C /usr/share/elasticsearch --strip-components 1
    sudo ln -sf /usr/share/elasticsearch/bin/* /usr/bin/
    configureMlControllerLibraryPath

    if ! cut -d: -f1 /etc/group | grep -q elastic; then
        printf -- '\nCreating group elastic.\n'
        sudo /usr/sbin/groupadd elastic
    fi
    sudo chown "$NON_ROOT_USER:elastic" -R /usr/share/elasticsearch

    # Verifying Elasticsearch installation
    if command -v "$PACKAGE_NAME" >/dev/null; then
        printf -- "%s installation completed.\n" "$PACKAGE_NAME"
    else
        printf -- "Error while installing %s. Exiting...\n" "$PACKAGE_NAME"
        exit 127
    fi

    # Run tests
    runTest
}

function runTest() {
    if [[ "$TESTS" == "true" ]]; then
        export JAVA_TOOL_OPTIONS="-Dfile.encoding=UTF8"
        grep -q "JAVA_TOOL_OPTIONS" "$BUILD_ENV" || printf -- "export JAVA_TOOL_OPTIONS=$JAVA_TOOL_OPTIONS\n" >> "$BUILD_ENV"
        # Always set RUNTIME_JAVA_HOME=/opt/java/jdk to make sure that the tests use it when using the distro provided OpenJDK.
        # This works around a gradle problem where gradle does not recognize the distro provided OpenJDK.
        export RUNTIME_JAVA_HOME=/opt/java/jdk
        grep -q "RUNTIME_JAVA_HOME" "$BUILD_ENV" || printf -- "export RUNTIME_JAVA_HOME=$RUNTIME_JAVA_HOME\n" >> "$BUILD_ENV"
        configureMlCppRepo
        # esql-datasource-parquet-rs tests need the locally built s390x library and cargo on PATH
        export NATIVE_BUILD=local
        [[ -f "$HOME/.cargo/env" ]] && source "$HOME/.cargo/env"

        cd "${SOURCE_ROOT}/elasticsearch"
        set +e
        # Run Elasticsearch test suite
        printf -- '\n Running Elasticsearch test suite.\n'
        ./gradlew --continue test internalClusterTest -Dtests.haltonfailure=false -Dtests.jvm.argline="-Xss2m" $ES9_OPTS $ML_CPP_GRADLE_OPTS |& tee -a ${SOURCE_ROOT}/logs/test_results_${JAVA_PROVIDED}.log

        printf -- '*****************************************************************************************************\n'
        printf -- 'Most test cases are expected to pass. A small number may fail or time out depending on host resources.\n\n'
        printf -- 'DenseVectorFieldMapperTests.testPushingDownExecutorAndThreads and DiskBBQDenseVectorFieldMapperTests.testKnnBBQIVFVectorsFormat\n'
        printf -- 'set node.processors=10 and fail on hosts with fewer than 10 CPUs (this host has %s).\n\n' "$CPU_NUM"
        printf -- 'Suites that are sensitive to host load, such as RuleQueryBuilderTests, may need an individual rerun to pass.\n'
        printf -- 'To rerun a test class, first run: source $HOME/setenv.sh\n'
        printf -- 'then run a command like:\n'
        printf -- '  ./gradlew :x-pack:plugin:ent-search:test --tests org.elasticsearch.xpack.application.rules.RuleQueryBuilderTests -Dtests.haltonfailure=false -Dtests.jvm.argline="-Xss2m" $ES9_OPTS $ML_CPP_GRADLE_OPTS\n\n'
        printf -- "Note: Environment variables needed for rerunning tests have been added to $HOME/setenv.sh\n"
        printf -- '*****************************************************************************************************\n'
        set -e
    fi
}

function logDetails() {
    printf -- 'SYSTEM DETAILS\n' >"$LOG_FILE"
    if [ -f "/etc/os-release" ]; then
        cat "/etc/os-release" >>"$LOG_FILE"
    fi

    cat /proc/version >>"$LOG_FILE"
    printf -- "\nDetected %s \n" "$PRETTY_NAME"
    printf -- "Request details : PACKAGE NAME= %s , VERSION= %s \n" "$PACKAGE_NAME" "$PACKAGE_VERSION" |& tee -a "$LOG_FILE"
}

# Print the usage message
function printHelp() {
    echo
    echo "Usage: "
    echo "  bash build_elasticsearch.sh [-d debug] [-y install-without-confirmation] [-t install-with-tests] [-k tar-only]"
    echo
}

while getopts "h?dytk" opt; do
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
        if command -v "$PACKAGE_NAME" >/dev/null; then
            esversion=$(elasticsearch --version |& sed -En 's/Version:\s+([0-9.]+).*/\1/p')
            printf -- "%s is detected with version %s .\n" "$PACKAGE_NAME" "$esversion" |& tee -a "$LOG_FILE"
            source "$HOME/setenv.sh"
            runTest |& tee -a "$LOG_FILE"
            exit 0
        fi
        ;;
    k)
        BUILD_TAR_ONLY="true"
        ;;
    esac
done

function printSummary() {
    printf -- '\n*****************************************************************************************************\n'
    printf -- "\n* Getting Started * \n"
    printf -- "Note: Environment Variables needed have been added to $HOME/setenv.sh\n"
    printf -- "      To set the Environment Variables needed for Elasticsearch, please run: source $HOME/setenv.sh \n"
    printf -- '\n\nStart Elasticsearch using: elasticsearch &\n'
    printf -- 'Set ELASTIC_PASSWORD from the startup output, or run: elasticsearch-reset-password -b -u elastic\n'
    printf -- 'Then verify with: curl --cacert /usr/share/elasticsearch/config/certs/http_ca.crt -u elastic:$ELASTIC_PASSWORD https://localhost:9200\n'
    printf -- '\n*****************************************************************************************************\n'
}

logDetails
prepare

printf -- "Installing %s %s for %s and %s\n" "$PACKAGE_NAME" "$PACKAGE_VERSION" "$DISTRO" "$JAVA_PROVIDED" |& tee -a "$LOG_FILE"
printf -- "Installing dependencies... it may take some time.\n"

case "$DISTRO" in
"rhel-8.10" | "rhel-9.6" | "rhel-9.8" | "rhel-10.0" | "rhel-10.2")
    sudo yum install -y curl git gzip tar wget patch make gcc gcc-c++ bzip2 zip unzip zlib-devel libxml2-devel python3 python3-devel python3-pip cmake ninja-build fontconfig |& tee -a "$LOG_FILE"
    if [[ "$DISTRO" == "rhel-8.10" ]]; then
	    sudo yum install -y gcc-toolset-13-gcc gcc-toolset-13-gcc-c++ |& tee -a "$LOG_FILE" || true
        sudo yum install -y python39 python39-devel python39-pip |& tee -a "$LOG_FILE" || true
        command -v python3.9 >/dev/null 2>&1 && export PYTHON_BIN="${PYTHON_BIN:-python3.9}"
    fi
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;

"sles-15.7" | "sles-16.0")
    sudo zypper install -y curl git gzip tar wget patch make gcc gcc-c++ fontconfig dejavu-fonts gawk bzip2 zip unzip zlib-devel libxml2-devel libexpat1 python3 python3-devel python3-pip cmake ninja | tee -a "$LOG_FILE"
    sudo zypper install -y python311 python311-devel python311-pip |& tee -a "$LOG_FILE" || true
    command -v python3.11 >/dev/null 2>&1 || sudo zypper install -y python39 python39-devel python39-pip |& tee -a "$LOG_FILE" || true
    sudo zypper install -y gcc14 gcc14-c++ libstdc++6-devel-gcc14 |& tee -a "$LOG_FILE" || true
    if [[ -n "${PYTHON_BIN:-}" ]] && ! "$PYTHON_BIN" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 8) else 1)' >/dev/null 2>&1; then
        PYTHON_BIN=""
    fi
    for python_candidate in python3.11 python3.10 python3.9 python3; do
        if command -v "$python_candidate" >/dev/null 2>&1 && "$python_candidate" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 8) else 1)' >/dev/null 2>&1; then
            export PYTHON_BIN="${PYTHON_BIN:-$python_candidate}"
            break
        fi
    done
    if [[ -z "${PYTHON_BIN:-}" ]]; then
        printf -- 'Python >= 3.8 is required to build PyTorch for ml-cpp on SLES.\n' |& tee -a "$LOG_FILE"
        exit 1
    fi
    if command -v gcc-14 >/dev/null 2>&1 && command -v g++-14 >/dev/null 2>&1; then
        export CC="$(command -v gcc-14)" CXX="$(command -v g++-14)"
        export CMAKE_C_COMPILER="$CC" CMAKE_CXX_COMPILER="$CXX"
    fi
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;

"ubuntu-22.04" | "ubuntu-24.04")
    sudo apt-get update
    sudo DEBIAN_FRONTEND=noninteractive apt-get install -y curl git gzip tar wget patch locales make gcc g++ bzip2 zip unzip zlib1g-dev libxml2-dev python3 python3-dev python3-pip cmake ninja-build |& tee -a "$LOG_FILE"
    sudo locale-gen en_US.UTF-8
    configureAndInstall |& tee -a "$LOG_FILE"
    ;;

*)
    printf -- "%s not supported \n" "$DISTRO" |& tee -a "$LOG_FILE"
    exit 1
    ;;
esac

cleanup
printSummary |& tee -a "$LOG_FILE"
