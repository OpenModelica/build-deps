# Multi-stage, shared image for Ubuntu and Debian.
#
# A single Dockerfile covers all supported Ubuntu and Debian versions.
# DISTRO and VERSION are the only per-image differences, plus a handful of
# version-specific Qt packages selected at build time.
#
# Stages / build targets:
#   base     OpenModelica build dependencies only (apt build-dep openmodelica)
#   venv     Python virtualenv at /opt/venv, built in isolation and copied later
#   full     the published BASE image: base + User's Guide toolchain + Qt + python
#   cmake-4  ADD-ON: full + CMake 4 from the official Kitware release
#   debug    ADD-ON: full + GDB, Valgrind, and other debugging tools
#   rust-nightly ADD-ON: full + the Rust nightly of OpenModelica
#   rust-nightly-aarch64 ADD-ON: rust-nightly + an aarch64 Linux cross toolchain
#   rust     ADD-ON: full + Rust toolchains + cross toolchains (Ubuntu only)
#   rust-emscripten ADD-ON: rust + Emscripten
#   omsimulator ADD-ON: full + X11 dev libs for the OMSimulator build
#
# No image has an aqt Qt kit: see "Qt kits" below.
#
# Build the base image (the `full` target):
#   docker build --target full --build-arg DISTRO=ubuntu --build-arg VERSION=26.04 \
#     --tag build-deps:ubuntu-26.04 apt
#   docker build --target full --build-arg DISTRO=debian --build-arg VERSION=13 \
#     --tag build-deps:debian-13 apt
#
# Build the CMake 4 add-on image (the `cmake-4` target):
#   docker build --target cmake-4 --build-arg DISTRO=ubuntu --build-arg VERSION=26.04 \
#     --tag build-deps:ubuntu-26.04-cmake-4 apt
#
# CI passes DISTRO, VERSION and the --target per image from .ci/matrix.yml.

ARG DISTRO=ubuntu
ARG VERSION=26.04
# Re-declare these with a bare `ARG <name>` in a stage to use them there; only a
# global default reaches a stage that way, never a parent stage's.
# A new sccache changes cache keys, so every image moves to it at once.
# rpm/Dockerfile has the same versions.
ARG SCCACHE_VERSION=0.20.1
ARG SCCACHE_SHA256=b9af6c4c812c0129478b417e16e01272031ee6324d5b8b30e8a7e8fd461d2b25
ARG OPENBLAS_VERSION=0.3.34

# ── base: OpenModelica build dependencies only ────────────────────────────────
FROM ${DISTRO}:${VERSION} AS base

# Image / OCI metadata (inherited by the stages built FROM this one)
LABEL maintainer="AnHeuermann" \
      description="OpenModelica build-deps Docker Image" \
      organization="OpenModelica"

LABEL org.opencontainers.image.vendor="OpenModelica" \
      org.opencontainers.image.authors="AnHeuermann" \
      org.opencontainers.image.description="OpenModelica build-deps base image" \
      org.opencontainers.image.source="https://github.com/OpenModelica/build-deps" \
      org.opencontainers.image.license="MIT"

ENV SHELL=/bin/bash \
    LANGUAGE=en_US:en \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8

# Ubuntu 22.04 lacks qt6-httpserver-dev, which only OpenModelica's MCP server
# needs; the pkg.openmodelica.nomcp build profile drops that dependency.
RUN export DEBIAN_FRONTEND=noninteractive && \
  apt-get update \
  && apt-get upgrade -qy \
  && apt-get dist-upgrade -qy \
  && apt-get install -qy --no-install-recommends \
    ca-certificates \
    curl \
    gnupg \
    lsb-release \
  && curl -fsSL https://build.openmodelica.org/apt/openmodelica.asc | gpg --dearmor -o /usr/share/keyrings/openmodelica-keyring.gpg \
  && echo \
    "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/openmodelica-keyring.gpg] https://build.openmodelica.org/apt \
    $(cat /etc/os-release | grep "\(UBUNTU\\|DEBIAN\\|VERSION\)_CODENAME" | sort | cut -d= -f 2 | head -1) \
    nightly" | tee /etc/apt/sources.list.d/openmodelica.list > /dev/null \
  && echo \
    "deb-src [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/openmodelica-keyring.gpg] https://build.openmodelica.org/apt \
    $(cat /etc/os-release | grep "\(UBUNTU\\|DEBIAN\\|VERSION\)_CODENAME" | sort | cut -d= -f 2 | head -1) \
    nightly" | tee -a /etc/apt/sources.list.d/openmodelica.list > /dev/null \
  && apt-get update \
  && if apt-cache show qt6-httpserver-dev > /dev/null 2>&1; then \
       apt-get build-dep -qy openmodelica; \
     else \
       apt-get build-dep -qy -P pkg.openmodelica.nomcp openmodelica; \
     fi \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# CI mounts fresh named volumes under /cache; Docker seeds an empty volume with
# the mount point's image permissions, so create them world-writable for the
# non-root Jenkins uid (emscripten/sccache/runtest/omlibrary/thirdparty caches).
RUN mkdir -p /cache/emscripten /cache/sccache /cache/runtest /cache/omlibrary \
             /cache/thirdparty \
  && chmod -R 0777 /cache

# ── venv: Python tooling, isolated so it caches independently ─────────────────
# Built once and copied into `full`. Uses the same python3 as `full` (same
# base image), so the relocated /opt/venv works there unchanged.
FROM base AS venv
RUN apt-get update \
  && apt-get install -qy --no-install-recommends python3-pip python3-venv \
  && rm -rf /var/lib/apt/lists/*
RUN python3 -m venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"
# breathe .. sphinxcontrib-programoutput are the User's Guide's own
# doc/UsersGuide/source/requirements.txt, copied instead of fetched from a
# permalink so it needs no re-pinning here; keep the two in sync.
# fmpy, junit_xml, simplejson and svgwrite are for the test suite, lxml for the
# OMSimulator Python bindings, numpy and scipy for their calibration
# (OMSimulator[calibration]) and its tests.
# gcovr is for -DOM_ENABLE_COVERAGE=ON (the jammy cmake-gcc Jenkins stages),
# from pip because the distro's is too old: its coverage-report target passes
# --gcov-ignore-errors=no_working_dir_found, which gcovr only has since 8.3.
RUN pip install --no-cache-dir \
    breathe \
    gitpython \
    natsort \
    "ompython >= 4.0" \
    pybtex \
    PyGithub \
    sphinx \
    sphinxcontrib-bibtex \
    sphinxcontrib-programoutput \
    fmpy==0.3.29 \
    "gcovr >= 8.3" \
    junit_xml \
    lxml \
    numpy \
    scipy \
    simplejson \
    svgwrite

# ── kits: the prebuilt sccache and OpenBLAS of apt-build's dep-kits.sh ───────
# The OpenModelica nightly bundles this single-threaded OpenBLAS, and the builds
# of pull requests use the same one. An add-on copies the one of its target to
# /opt/openblas/<Rust target triple>. rpm/Dockerfile has a copy of this stage.
FROM base AS kits
ARG SCCACHE_VERSION
ARG SCCACHE_SHA256
ARG OPENBLAS_VERSION
ARG KITS_URL=https://build.openmodelica.org/build-deps
RUN apt-get update \
  && apt-get install --no-install-recommends -qy curl ca-certificates xz-utils \
  && rm -rf /var/lib/apt/lists/*
COPY <<'EOF' /usr/local/bin/get-kit
#!/bin/sh
# get-kit NAME VERSION KIT SHA256 DEST
set -e
curl -sSfL -o /tmp/kit.tar.xz "$KITS_URL/$1/$2/$1-$2-$3.tar.xz"
echo "$4  /tmp/kit.tar.xz" | sha256sum -c -
mkdir -p "$5"
tar -xJf /tmp/kit.tar.xz -C "$5" --strip-components=1
rm /tmp/kit.tar.xz
EOF
RUN chmod +x /usr/local/bin/get-kit \
  && get-kit sccache ${SCCACHE_VERSION} linux-x86_64 ${SCCACHE_SHA256} /opt/sccache \
  && get-kit openblas ${OPENBLAS_VERSION} linux-x86_64 \
       83fb8a16bf9e535b89c8d2911893391b9cb762ceac02b2f0202e487c5d252840 /opt/openblas/x86_64-unknown-linux-gnu \
  && get-kit openblas ${OPENBLAS_VERSION} linux-aarch64 \
       a818179d2647b36abdf6dd62920350d9796bbc0f406ded1521340343f43d111f /opt/openblas/aarch64-unknown-linux-gnu \
  && get-kit openblas ${OPENBLAS_VERSION} windows-x86_64 \
       3e21271dea2985c64f65186027d2296f6517f7c5081875f067122dd51f83eb61 /opt/openblas/x86_64-pc-windows-msvc \
  && get-kit openblas ${OPENBLAS_VERSION} freebsd-x86_64 \
       ccfd89c055de0d642a3c2526fdaff37711cfa4780e08ca123c9d4d5466c511ce /opt/openblas/x86_64-unknown-freebsd

# ── rustdeps: Dependencies for the Rust build (Ubuntu only) ───────────────────
# Built once and copied into `rust`. Not used for Debian images.
FROM base AS rustdeps
RUN apt-get update \
  && apt-get install --no-install-recommends -qy curl \
  && rm -rf /var/lib/apt/lists/*

# Specific versions needed for caching Rust crates
ARG RUST_NIGHTLY="nightly-2026-05-31"
# Upstream binaryen: the crates.io wasm-opt is stuck at binaryen 116 and Ubuntu's
# apt build is 120; the wasm-bindgen OpenModelica builds in-tree is newer and
# emits newer opcodes.
ARG BINARYEN_VERSION="version_130"
ARG BINARYEN_SHA256="0a18362361ad05465118cd8eeb72edaeec89de6894bc283576ef4e07aa3babcc"
# 0.23.4 passes a `-Wl,<path>` input file to zig cc positionally (rust-cross/
# cargo-zigbuild#477), which detaches the list from `-exported_symbols_list`, so
# the zigprime cdylib below fails to link for *-apple-darwin.
ARG CARGO_ZIGBUILD_VERSION="0.23.3"

ENV RUSTUP_HOME=/opt/rust/rustup \
  CARGO_HOME=/opt/rust/cargo \
  XWIN_CACHE_DIR=/opt/cargo-xwin
COPY --from=kits /opt/sccache/sccache /opt/rust/cargo/bin/sccache

# Install Rust
RUN curl https://sh.rustup.rs | bash -s -- -y \
      --profile minimal \
      --default-toolchain "${RUST_NIGHTLY}" \
      --target aarch64-unknown-linux-gnu \
      --target x86_64-pc-windows-msvc \
      --target aarch64-pc-windows-msvc \
      --target x86_64-apple-darwin \
      --target aarch64-apple-darwin \
      --target x86_64-unknown-freebsd \
      --target wasm32-unknown-unknown \
      --target wasm32-wasip1 \
      --target wasm32-unknown-emscripten \
      --target wasm32-wasip1-threads && \
    . "$CARGO_HOME/env" && \
    which cargo && cargo --version && \
    rustup component add rustc-codegen-cranelift-preview clippy rustfmt rust-src && \
    cargo install cargo-nextest --locked && \
    curl -sSfL "https://github.com/WebAssembly/binaryen/releases/download/${BINARYEN_VERSION}/binaryen-${BINARYEN_VERSION}-x86_64-linux.tar.gz" -o /tmp/binaryen.tar.gz && \
    echo "${BINARYEN_SHA256}  /tmp/binaryen.tar.gz" | sha256sum -c - && \
    tar -xzf /tmp/binaryen.tar.gz -C /tmp && \
    install -m755 "/tmp/binaryen-${BINARYEN_VERSION}/bin/wasm-opt" "$CARGO_HOME/bin/wasm-opt" && \
    install -m755 "/tmp/binaryen-${BINARYEN_VERSION}/bin/wasm-merge" "$CARGO_HOME/bin/wasm-merge" && \
    rm -rf /tmp/binaryen.tar.gz "/tmp/binaryen-${BINARYEN_VERSION}" && \
    cargo install --locked cargo-xwin && \
    cargo install --locked cargo-zigbuild --version "${CARGO_ZIGBUILD_VERSION}" && \
    rm -rf "$CARGO_HOME/registry" "$CARGO_HOME/git" \
           "$CARGO_HOME/.package-cache" \
           "$HOME/.rustup/downloads" "$HOME/.rustup/tmp" \
           "${CARGO_TARGET_DIR:-/nonexistent}" && \
    mkdir -p "$CARGO_HOME/registry" /opt/cargo-xwin && chmod ugo+rwx -R /opt/rust /opt/cargo-xwin

# ── emsdk: Emscripten, for the rust-emscripten add-on ─────────────────────────
# Each Qt minor targets one Emscripten version (QT_EMCC_VERSION in the
# qconfig.pri of its wasm kit); 6.12.x wants 5.0.5. emsdk tags each release, and
# its checkout decides the node it installs. Ubuntu has 3.1.69.
FROM base AS emsdk
ARG EMSDK_VERSION=5.0.5
RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
  && apt-get install -y --no-install-recommends git python3 ca-certificates xz-utils \
  && git clone --depth 1 --branch "${EMSDK_VERSION}" https://github.com/emscripten-core/emsdk.git /opt/emsdk \
  && cd /opt/emsdk \
  && ./emsdk install "${EMSDK_VERSION}" \
  && ./emsdk activate "${EMSDK_VERSION}" \
  && rm -rf /opt/emsdk/.git /var/lib/apt/lists/*

# ── Qt kits: in no image ──────────────────────────────────────────────────────
# A kit is 1-2 GB and cannot be a layer that the images share. The kits are in
# /mnt/Qt on openmodelica.org, in the <version>/<kit> layout of aqt: the
# maintenance job of apt-build installs them there (qt-kits.sh, which has the
# list of kits) and syncs the directory to /var/lib/jenkins/Qt on each agent,
# and the OpenModelica stages mount it read-only at /opt/Qt. .CI/common.groovy
# of OpenModelica selects the version (qtVersion()).
#
# What follows is what installed the kits into the images, kept as the
# documentation of what to install. A developer uses the same aqt commands.
#
# ARG QT_VERSION=6.12.1
# # The desktop kits take the same modules; the wasm one has its own list. No
# # qtpdf: nothing asks for a Pdf component (the QPdfWriter uses are QtGui), and
# # it does not resolve for win64_msvc2022_arm64_cross_compiled.
# # qt5compat is Core5Compat and qtwebengine the Documentation view, both
# # find_package(... REQUIRED); qtwebsockets is what qthttpserver needs to
# # resolve, as the distro package set already reflects. qtquicktimeline is what
# # Quick3D's AssetUtils library links.
# ARG QT_DESKTOP_MODULES="qt5compat qtwebchannel qtwebengine qtwebsockets qtpositioning qthttpserver qtquick3d qtquicktimeline qtshadertools"
#
# FROM base AS qtdeps
# # Released aqtinstall is 3.3.0, which cannot fetch the Updates.xml checksum from
# # download.qt.io and so does not see the Windows kits of Qt 6.11 and later at
# # all, nor the versioned Qt WebEngine extension of Qt 6.12. Swappable for
# # aqtinstall>=3.4.0 once that releases.
# ARG AQTINSTALL="aqtinstall @ git+https://github.com/miurahr/aqtinstall.git@4c759852b1108cc801d8e24979136b895b5155d4"
# # Two jammy-only problems, both from its python being from 2022, and the probe
# # is what keeps the fix off every other distro. pip 22.0.2 predates
# # --break-system-packages (pip 23.0) and rejects it outright, and nothing on
# # jammy is marked externally-managed to need it. Its setuptools 59.6 then leaks
# # into pip's build isolation, where setuptools_scm fails the aqtinstall sdist
# # with "AttributeError: ignore_egg_info_in_manifest", so pip and setuptools are
# # brought up to date first -- which also makes the flag available below.
# # Upgrading pip is jammy-only on purpose: where the distro ships a modern pip it
# # has no RECORD file, and `pip install --upgrade pip` fails trying to uninstall it.
# RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
#   && apt-get install -y --no-install-recommends python3 python3-pip ca-certificates git \
#   && if ! python3 -m pip install --help | grep -q -- --break-system-packages; then \
#        python3 -m pip install --no-cache-dir --upgrade pip setuptools; \
#      fi \
#   && python3 -m pip install --no-cache-dir --break-system-packages "${AQTINSTALL}" \
#   && rm -rf /var/lib/apt/lists/*
#
# FROM qtdeps AS qt-host
# ARG QT_VERSION
# ARG QT_DESKTOP_MODULES
# RUN aqt install-qt linux desktop ${QT_VERSION} linux_gcc_64 -m ${QT_DESKTOP_MODULES} -O /opt/Qt
#
# FROM qtdeps AS qt-wasm
# ARG QT_VERSION
# RUN aqt install-qt all_os wasm ${QT_VERSION} wasm_singlethread -m qt5compat qtquick3d qtshadertools -O /opt/Qt \
#   && chmod +x /opt/Qt/${QT_VERSION}/wasm_singlethread/bin/qt-cmake \
#               /opt/Qt/${QT_VERSION}/wasm_singlethread/bin/qt-cmake-create \
#               /opt/Qt/${QT_VERSION}/wasm_singlethread/bin/qt-configure-module
#
# FROM qtdeps AS qt-win-x86_64
# ARG QT_VERSION
# ARG QT_DESKTOP_MODULES
# RUN aqt install-qt windows desktop ${QT_VERSION} win64_msvc2022_64 -m ${QT_DESKTOP_MODULES} -O /opt/Qt
#
# FROM qtdeps AS qt-win-aarch64
# ARG QT_VERSION
# ARG QT_DESKTOP_MODULES
# RUN aqt install-qt windows desktop ${QT_VERSION} win64_msvc2022_arm64_cross_compiled -m ${QT_DESKTOP_MODULES} -O /opt/Qt
#
# # Qt ships one macOS desktop kit, and it is universal (x86_64 + arm64), so both
# # macOS targets use it.
# FROM qtdeps AS qt-mac
# ARG QT_VERSION
# ARG QT_DESKTOP_MODULES
# RUN aqt install-qt mac desktop ${QT_VERSION} clang_64 -m ${QT_DESKTOP_MODULES} -O /opt/Qt

# ── full: the published base image ────────────────────────────────────────────
#   - tools to build the User's Guide (common to all versions)
#   - Qt5/Qt6 packages selected by distro and version:
#       ubuntu:22.04  older Qt6 (Jammy), lacks some packages added in 24.04+
#       debian:12     Bookworm Qt6, needs the Quick3D tools listed explicitly
#       *             Ubuntu 24.04+ and Debian 13+
FROM base AS full

# Package lists as build-args, so they are easy to read and to override:
#   - COMMON_PKGS      : tools common to all distro versions (User's Guide, …)
#   - QT_PKGS_22_04    : Qt set for Ubuntu Jammy (older Qt6)
#   - QT_PKGS_DEBIAN_12: Qt set for Debian Bookworm; adds qt6-quick3d-dev-tools
#                        and omits qt6-httpserver-dev, which base's build-dep
#                        already installs (Bookworm ships 6.4.2)
#   - QT_PKGS          : Qt set for Ubuntu 24.04+ and Debian 13+ (the default)
#                        Jammy/Bookworm qt6-quick3d-dev pulls in neither its
#                        tools (balsam) nor ShaderTools. Noble's does not pull in
#                        ShaderTools either, only 26.04's and Trixie's do, and
#                        Quick3D's RuntimeRender config requires it: without
#                        qt6-shadertools-dev, find_package(Qt6 COMPONENTS
#                        Quick3D) fails, and with it OMEdit's configure.
#   - INTEL_OCL_PKGS   : Intel OpenCL ICD; empty for Debian 13 (not in Trixie).
#                        ocl-icd-opencl-dev + pocl-opencl-icd in COMMON_PKGS
#                        still provide the ICD loader and a CPU runtime.
#   - CLANG_RT_PKGS    : the compiler-rt libraries of the default clang, e.g.
#                        the profile runtime that `clang --coverage` links.
#                        Ubuntu 22.04 has no libclang-rt-dev.
#   - UBUNTU_PKGS      : packaging tools, installed on Ubuntu only: rpm (which
#                        is what ships /usr/bin/rpmbuild here -- Debian and
#                        Ubuntu do not split out an rpm-build package), plus
#                        the lintian and rpmlint package linters.
ARG COMMON_PKGS="\
    aspell \
    bibtex2html \
    bison \
    ccache \
    clang-tools \
    devscripts \
    docker.io \
    doxygen \
    equivs \
    flex \
    git \
    gnuplot-nox \
    graphviz \
    inkscape \
    jq \
    latexmk \
    libcurl4-gnutls-dev \
    libexpat1-dev \
    libhdf5-dev \
    libminizip-dev \
    libmldbm-perl \
    llvm \
    llvm-dev \
    locales \
    ocl-icd-opencl-dev \
    opencl-headers \
    pandoc \
    pocl-opencl-icd \
    poppler-utils \
    psmisc \
    python3-pip \
    python3-venv \
    subversion \
    texlive-base \
    texlive-bibtex-extra \
    texlive-lang-greek \
    texlive-latex-extra \
    unzip \
    wget \
    xsltproc \
    xvfb \
    zip"
# libqt6webenginecore6-bin ships /usr/lib/qt6/libexec/QtWebEngineProcess, the
# helper process QtWebEngine spawns on the first QWebEngineView. Nothing
# depends on or recommends it, so without it a Qt6 build links and starts but
# aborts with "Could not find QtWebEngineProcess" as soon as a view is shown.
ARG QT_PKGS_22_04="\
    libqt6core5compat6-dev \
    libqt6opengl6-dev \
    libqt6openglwidgets6 \
    libqt6svg6-dev \
    libqt6webenginecore6-bin \
    qt6-base-dev \
    qt6-l10n-tools \
    qt6-tools-dev \
    qt6-tools-dev-tools \
    qt6-webengine-dev \
    qt6-webengine-dev-tools \
    qt6-quick3d-dev \
    qt6-quick3d-dev-tools \
    libqt6shadertools6-dev \
    qttools5-dev \
    qtwebengine5-dev"
ARG QT_PKGS_DEBIAN_12="\
    libqt6core5compat6-dev \
    libqt6opengl6-dev \
    libqt6openglwidgets6 \
    libqt6svg6-dev \
    libqt6webenginecore6-bin \
    qt6-base-dev \
    qt6-scxml-dev \
    qt6-tools-dev \
    qt6-tools-dev-tools \
    qt6-webengine-dev \
    qt6-websockets-dev \
    qt6-quick3d-dev \
    qt6-quick3d-dev-tools \
    qt6-shadertools-dev \
    qtwebengine5-dev"
ARG QT_PKGS="\
    libqt6core5compat6-dev \
    libqt6opengl6-dev \
    libqt6openglwidgets6 \
    libqt6svg6-dev \
    libqt6webenginecore6-bin \
    qt6-base-dev \
    qt6-httpserver-dev \
    qt6-scxml-dev \
    qt6-tools-dev \
    qt6-tools-dev-tools \
    qt6-webengine-dev \
    qt6-websockets-dev \
    qt6-quick3d-dev \
    qt6-shadertools-dev \
    qtwebengine5-dev"
ARG INTEL_OCL_PKGS="intel-opencl-icd"
ARG CLANG_RT_PKGS="libclang-rt-dev"
ARG UBUNTU_PKGS="\
    lintian \
    rpm \
    rpmlint"
RUN export DEBIAN_FRONTEND=noninteractive && \
  apt-get update \
  && . /etc/os-release \
  && case "${ID}:${VERSION_ID}" in \
       ubuntu:22.04) qt="${QT_PKGS_22_04}" ;; \
       debian:12)    qt="${QT_PKGS_DEBIAN_12}" ;; \
       *)            qt="${QT_PKGS}" ;; \
     esac \
  && case "${ID}" in \
       ubuntu) extra="${UBUNTU_PKGS}" ;; \
       *)      extra="" ;; \
     esac \
  && case "${ID}:${VERSION_ID}" in \
       ubuntu:22.04) clang_rt="" ;; \
       *)            clang_rt="${CLANG_RT_PKGS}" ;; \
     esac \
  && apt-get install -qy ${COMMON_PKGS} ${qt} ${INTEL_OCL_PKGS} ${extra} ${clang_rt} \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# Pull in the venv built in its own stage instead of rebuilding it here.
COPY --from=venv /opt/venv /opt/venv
ENV PATH="/opt/venv/bin:$PATH"

# Stable Rust toolchain from upstream rustup rather than the distro package,
# which is only a rustup-init on some of them, and sccache. libssl-dev is for
# the openssl-sys of omc.
# The `rust` add-on below overrides this with its own nightly in /opt/rust.
ENV RUSTUP_HOME=/usr/local/rustup \
  CARGO_HOME=/usr/local/cargo \
  PATH=/usr/local/cargo/bin:$PATH
COPY --from=kits /opt/sccache/sccache /usr/local/cargo/bin/sccache
RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
  && apt-get install -qy --no-install-recommends curl libssl-dev pkg-config \
  && curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
     | sh -s -- -y --no-modify-path --profile minimal --default-toolchain stable \
  && rm -rf "$CARGO_HOME/registry" "$CARGO_HOME/git" \
  && chmod ugo+rwx -R /usr/local/rustup /usr/local/cargo \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# ── cmake-4 add-on: full + CMake 4 from the official Kitware release ──────────
# Overrides any apt-provided cmake. Built with `--target cmake-4`.
FROM full AS cmake-4
LABEL org.opencontainers.image.description="OpenModelica build-deps with latest CMake 4"
ARG CMAKE_VERSION=4.3.4
RUN curl -fsSL "https://github.com/Kitware/CMake/releases/download/v${CMAKE_VERSION}/cmake-${CMAKE_VERSION}-linux-$(uname -m).sh" \
      -o /tmp/cmake-install.sh \
  && chmod +x /tmp/cmake-install.sh \
  && /tmp/cmake-install.sh --skip-license --prefix=/usr/local \
  && rm /tmp/cmake-install.sh

# ── debug add-on: full + GDB, Valgrind, and other debugging tools ─────────────
# Overrides nothing in full; adds debuggers and profilers on top.
# Built with `--target debug`.
FROM full AS debug
LABEL org.opencontainers.image.description="OpenModelica build-deps with debug tools"
RUN export DEBIAN_FRONTEND=noninteractive && \
  apt-get update \
  && . /etc/os-release \
  && case "${ID}" in \
       ubuntu) linux_perf="linux-tools-generic" ;; \
       *)      linux_perf="linux-perf" ;; \
     esac \
  && apt-get install -qy \
    gdb \
    valgrind \
    ${linux_perf} \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# ── rust-nightly add-on: full + the Rust nightly of OpenModelica ──────────────
# Where the linux64 stages of the Rust nightly run. Not FROM rust: `full` has
# rustup and sccache already, and the nightly hands the wasm artifacts over
# prebuilt, so none of the cross toolchains earn their size.
#
# The toolchain has the components and targets of OpenModelica's
# rust-toolchain.toml, as rustup installs the missing ones in each new
# container. RUST_NIGHTLY must match its channel. Only the new toolchain is made
# writable: a recursive chmod of /usr/local/rustup copies the stable toolchain
# of `full` into the layer.
#
# patchelf deploys the Qt kit into an install tree (.CI/scripts/linux-deploy.sh);
# Qt ships no linuxdeployqt. libxcb-cursor0 is here to be deployed, not used: the
# xcb plugin has loaded it by name since Qt 6.5, so no import table names it.
FROM full AS rust-nightly
LABEL org.opencontainers.image.description="OpenModelica build-deps with the Rust nightly of OpenModelica"
ARG RUST_NIGHTLY=nightly-2026-05-31
RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
  && apt-get install -qy --no-install-recommends patchelf libxcb-cursor0 \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*
RUN rustup toolchain install ${RUST_NIGHTLY} --profile minimal \
      --component rustc-codegen-cranelift-preview --component clippy \
      --component rustfmt --component rust-src \
      --target wasm32-unknown-unknown --target wasm32-wasip1 \
  && chmod -R ugo+rwX "$RUSTUP_HOME"/toolchains/${RUST_NIGHTLY}-* "$RUSTUP_HOME"/update-hashes
COPY --from=kits /opt/openblas/x86_64-unknown-linux-gnu /opt/openblas/x86_64-unknown-linux-gnu

# ── rust-nightly-aarch64 add-on: an aarch64 Linux cross toolchain ────────────
# Ubuntu only: the arm64 packages come from ports.ubuntu.com. Cross-compiles the
# aarch64 command-line tools on an x86-64 agent. No GUI: Qt has no ARM64 Linux
# kit below GLIBC_2.38 (Ubuntu 24.04).
#
# Unlike the Windows and macOS targets this cross has a real gfortran, so nothing
# has to give up MOO or the optimization module.
#
# The rustc target goes in for both toolchains the tree uses: OpenModelica.rs
# pins the nightly, SimulationRuntime/rust builds with stable.
FROM rust-nightly AS rust-nightly-aarch64
LABEL org.opencontainers.image.description="OpenModelica build-deps with an aarch64 Linux cross toolchain"
ARG RUST_NIGHTLY=nightly-2026-05-31
# `apt-get build-dep -a arm64 openmodelica` cannot be used: Build-Depends names
# libboost-all-dev, which pulls libopenmpi-dev -> a native gfortran-11:arm64, and
# a foreign-arch compiler is not co-installable. So the target-side dev packages
# are named here: Build-Depends minus the `:native` host tools and the GUI
# libraries, with boost cut to the components the tree links.
#
# --force-overwrite is for one packaging bug: libcurl4-gnutls-dev is
# Multi-Arch: same but its /usr/bin/curl-config differs per architecture. The
# arm64 copy wins, which is right here -- nothing builds host-side against curl.
ARG ARM64_DEV_PKGS="\
    libboost-filesystem-dev:arm64 \
    libboost-program-options-dev:arm64 \
    libboost-system-dev:arm64 \
    libcurl4-gnutls-dev:arm64 \
    libexpat1-dev:arm64 \
    libffi-dev:arm64 \
    libhdf5-dev:arm64 \
    liblapack-dev:arm64 \
    libminizip-dev:arm64 \
    libncurses5-dev:arm64 \
    libreadline-dev:arm64 \
    libsqlite3-dev:arm64 \
    libssl-dev:arm64 \
    uuid-dev:arm64 \
    zlib1g-dev:arm64"
RUN export DEBIAN_FRONTEND=noninteractive && . /etc/os-release \
  && dpkg --add-architecture arm64 \
  && sed -i -E 's|^(deb(-src)?) (http)|\1 [arch=amd64] \3|' /etc/apt/sources.list \
  && for s in ${VERSION_CODENAME} ${VERSION_CODENAME}-updates \
              ${VERSION_CODENAME}-backports ${VERSION_CODENAME}-security; do \
       echo "deb [arch=arm64] http://ports.ubuntu.com/ubuntu-ports $s main restricted universe multiverse"; \
     done > /etc/apt/sources.list.d/arm64.list \
  && apt-get update \
  && apt-get install -qy --no-install-recommends \
       -o Dpkg::Options::=--force-overwrite \
       crossbuild-essential-arm64 \
       gfortran-aarch64-linux-gnu \
       ${ARM64_DEV_PKGS} \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*
# Only the files that rustup adds or changes: a chmod of the toolchains copies
# them into this layer.
RUN touch /tmp/rustup-stamp \
  && rustup target add aarch64-unknown-linux-gnu \
  && rustup target add --toolchain ${RUST_NIGHTLY} aarch64-unknown-linux-gnu \
  && find "$RUSTUP_HOME" -cnewer /tmp/rustup-stamp -exec chmod ugo+rwX {} + \
  && rm /tmp/rustup-stamp
COPY --from=kits /opt/openblas/aarch64-unknown-linux-gnu /opt/openblas/aarch64-unknown-linux-gnu

# ── rust add-on: full + Rust toolchains + cross toolchains ────────────────────
# Ubuntu only (uses flang). Built with `--target rust`. cargo-xwin and zig build
# the C libraries for the Windows and macOS targets inside this image. The Qt
# kits of all targets are mounted from the agent (see "Qt kits"), and so is the
# xwin kit of apt-build's dep-kits.sh at $XWIN_CACHE_DIR/xwin: the MSVC CRT and
# the Windows SDK must not be redistributed.
FROM full AS rust
LABEL org.opencontainers.image.description="OpenModelica build-deps (Ubuntu) for the Rust targets"

ENV RUSTUP_HOME=/opt/rust/rustup \
  CARGO_HOME=/opt/rust/cargo \
  XWIN_CACHE_DIR=/opt/cargo-xwin \
  CARGO_ZIGBUILD_CACHE_DIR=/opt/cargo-zigbuild \
  ZIG_GLOBAL_CACHE_DIR=/opt/zig-cache \
  PATH=/opt/rust/cargo/bin:$PATH

COPY --from=rustdeps /opt/rust /opt/rust
COPY --from=rustdeps /opt/cargo-xwin /opt/cargo-xwin

# Not recursive - we don't want to duplicate the layer
RUN chmod ugo+rwx /opt/cargo-xwin

RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
  && apt-get install -qy \
    gdb \
    lld \
    wasi-libc \
    libclang-rt-dev-wasm32 \
    wine \
    nsis \
    wixl \
    mold \
    llvm \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# zig from apt is too old
ARG ZIGLANG_VERSION="0.16.0"
RUN pip install --no-cache-dir "ziglang==${ZIGLANG_VERSION}" \
  && python3 -m ziglang version

# Prime zig's libc/compiler_rt cache for the FMU-loader cross targets. Under its
# own CARGO_HOME: running cargo as root in the shared one leaves a root-owned
# $CARGO_HOME/.package-cache behind, and when cargo cannot open that file it
# drops the package cache lock *silently* (it tolerates a read-only CARGO_HOME),
# so concurrent cargo processes corrupt each other's git checkouts.
RUN export CARGO_HOME=/tmp/zigprime-cargo \
  && mkdir -p /tmp/zigprime/src && cd /tmp/zigprime \
  && printf '[package]\nname = "zigprime"\nversion = "0.0.0"\nedition = "2021"\n[lib]\ncrate-type = ["cdylib"]\n' > Cargo.toml \
  && echo '#[no_mangle] pub extern "C" fn zigprime() {}' > src/lib.rs \
  && for t in aarch64-unknown-linux-gnu x86_64-apple-darwin aarch64-apple-darwin x86_64-unknown-freebsd; do \
       cargo zigbuild --release --target "$t" || exit 1; \
     done \
  && cd / && rm -rf /tmp/zigprime /tmp/zigprime-cargo \
  && chmod ugo+rwx -R /opt/zig-cache /opt/cargo-zigbuild

# .dmg without hdiutil: xorrisofs writes the HFS+ image (mkfs.hfsplus would need a
# loop mount), libdmg-hfsplus' `dmg` compresses it. Not packaged by Debian.
RUN export DEBIAN_FRONTEND=noninteractive && apt-get update \
  && apt-get install -qy --no-install-recommends xorriso \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

ARG LIBDMG_HFSPLUS_COMMIT="1cc791e4173da9cb0b0cc16c5a1aaa25d5eb5efa"
RUN git clone https://github.com/fanquake/libdmg-hfsplus /tmp/libdmg \
  && git -C /tmp/libdmg checkout --quiet ${LIBDMG_HFSPLUS_COMMIT} \
  && cmake -S /tmp/libdmg -B /tmp/libdmg/build -DCMAKE_BUILD_TYPE=Release \
  && cmake --build /tmp/libdmg/build --parallel "$(nproc)" --target dmg-bin \
  && install -m 0755 /tmp/libdmg/build/dmg/dmg /usr/local/bin/dmg \
  && rm -rf /tmp/libdmg \
  && dmg 2>&1 | head -1

# The OpenBLAS of the linux64, win64 and freebsd-x86_64 builds.
COPY --from=kits /opt/openblas/x86_64-unknown-linux-gnu /opt/openblas/x86_64-unknown-linux-gnu
COPY --from=kits /opt/openblas/x86_64-pc-windows-msvc /opt/openblas/x86_64-pc-windows-msvc
COPY --from=kits /opt/openblas/x86_64-unknown-freebsd /opt/openblas/x86_64-unknown-freebsd

# ── rust-emscripten add-on: rust + Emscripten ─────────────────────────────────
# For the web targets. The Qt for WebAssembly kit is mounted from the agent.
FROM rust AS rust-emscripten
LABEL org.opencontainers.image.description="OpenModelica build-deps for the WebAssembly targets"
ENV EMSDK=/opt/emsdk \
  PATH=/opt/emsdk:/opt/emsdk/upstream/emscripten:$PATH
COPY --from=emsdk /opt/emsdk /opt/emsdk

# ── OMSimulator add-on: full + X11 dev libs OMSimulator's GUI links against ───
# Mirrors OMSimulator/.CI/cache/Dockerfile. The AddressSanitizer runtime is not
# installed explicitly; the gcc/g++ toolchain pulls in its matching libasan when
# building with -fsanitize=address. Built with `--target omsimulator`.
FROM full AS omsimulator
LABEL org.opencontainers.image.description="OMSimulator build-deps"
RUN export DEBIAN_FRONTEND=noninteractive && \
  apt-get update \
  && apt-get install -qy \
    libxcursor-dev \
    libxi-dev \
    libxinerama-dev \
    libxrandr-dev \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

# PySide6, pyqtgraph and scipy: OMSimulator/src/OMSimulatorGui's own runtime
# dependencies (its requirements.txt), installed into the venv from `full`.
RUN pip install --no-cache-dir \
    PySide6 \
    pyqtgraph \
    scipy
