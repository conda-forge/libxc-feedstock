#!/usr/bin/env bash

set -ex

if [[ ! -z "${cuda_compiler_version+x}" && "${cuda_compiler_version}" != "None" ]]; then
    NVCC="$(command -v nvcc)"
    NVCFLAGS=""

    # A good balance between broad support and storage footprint (resp. compilation time) is to add sm_100 and sm_120.
    if [[ "$target_platform" == "linux-ppc64le" ]]; then
        CMAKE_ARGS="${CMAKE_ARGS} -DCMAKE_CUDA_ARCHITECTURES='80-real;100'"
    elif [[ "$target_platform" == "linux-aarch64" ]]; then
        CMAKE_ARGS="${CMAKE_ARGS} -DCMAKE_CUDA_ARCHITECTURES='80-real;100-real;120'"
    else
        CMAKE_ARGS="${CMAKE_ARGS} -DCMAKE_CUDA_ARCHITECTURES='80-real;100-real;120'"
    fi

    NVCFLAGS+=" -O3 -std=c++17 --compress-mode=size --compiler-options ${CXXFLAGS// /,}"
    ENABLE_CUDA=ON
    DERIV=4
    if [[ "$target_platform" == "linux-aarch64" && "${cuda_compiler_version}" == "12.9" ]]; then
        DERIV=3
    fi
elif [[ "$target_platform" == "linux-aarch64" ]]; then
    ENABLE_CUDA=OFF
    DERIV=4
else
    ENABLE_CUDA=OFF
    DERIV=4
fi

if [ "$(uname)" == "Darwin" ]; then
    ENABLE_FORTRAN=ON
fi
if [ "$(uname)" == "Linux" ]; then
    ENABLE_FORTRAN=ON
fi

# GCC's pre-RA scheduler (on by default for aarch64, off for x86) runs for hours
# on libxc's huge straight-line maple2c kernels at MAXORDER=4 and eventually OOMs.
if [[ "$target_platform" == "linux-aarch64" ]]; then
  CFLAGS="${CFLAGS} -fno-schedule-insns"
fi

# disable -fno-plt due to https://bugs.llvm.org/show_bug.cgi?id=51863 due to some GCC bug
if [[ "$target_platform" == "linux-ppc64le" ]]; then
  CFLAGS="$(echo $CFLAGS | sed 's/-fno-plt //g')"
  CXXFLAGS="$(echo $CXXFLAGS | sed 's/-fno-plt //g')"
fi

if [ ${target_platform} == "linux-ppc64le" ]; then
  ${BUILD_PREFIX}/bin/cmake ${CMAKE_ARGS} \
    -H${SRC_DIR} \
    -Bbuild \
    -G"Ninja" \
    -DCMAKE_INSTALL_PREFIX=${PREFIX} \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER=${CC} \
    -DCMAKE_C_FLAGS="${CFLAGS}" \
    -DCMAKE_CUDA_COMPILER="${NVCC}" \
    -DCMAKE_CUDA_FLAGS="${NVCFLAGS}" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DNAMESPACE_INSTALL_INCLUDEDIR="/" \
    -DBUILD_SHARED_LIBS=ON \
    -DENABLE_PYTHON=OFF \
    -DENABLE_FORTRAN=${ENABLE_FORTRAN} \
    -DENABLE_CUDA=${ENABLE_CUDA} \
    -DENABLE_XHOST=OFF \
    -DBUILD_TESTING=ON \
    -DMAXORDER=${DERIV}
else
  export CMAKE_BUILD_PARALLEL_LEVEL=2
  ${BUILD_PREFIX}/bin/cmake ${CMAKE_ARGS} \
    -H${SRC_DIR} \
    -Bbuild \
    -G"Ninja" \
    -DCMAKE_INSTALL_PREFIX=${PREFIX} \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_C_COMPILER=${CC} \
    -DCMAKE_C_FLAGS="${CFLAGS}" \
    -DCMAKE_CUDA_COMPILER="${NVCC}" \
    -DCMAKE_CUDA_FLAGS="${NVCFLAGS}" \
    -DCMAKE_INSTALL_LIBDIR=lib \
    -DNAMESPACE_INSTALL_INCLUDEDIR="/" \
    -DBUILD_SHARED_LIBS=ON \
    -DENABLE_PYTHON=OFF \
    -DENABLE_FORTRAN=${ENABLE_FORTRAN} \
    -DENABLE_CUDA=${ENABLE_CUDA} \
    -DENABLE_XHOST=OFF \
    -DBUILD_TESTING=ON \
    -DMAXORDER=${DERIV}
fi

cmake --build build --parallel 1 --target \
      CMakeFiles/xc.dir/src/gga_c_pbe_erf_gws.c.o \
      CMakeFiles/xc.dir/src/lda_xc_ksdt.c.o
cmake --build build --target install

# If building with ENABLE_PYTHON=ON, relocate python scripts to expected location:
# (Avoiding setup.py which runs cmake again, separately)
#mkdir -p ${SP_DIR}
#mv ${PREFIX}/lib/pylibxc ${SP_DIR}/

if [[ -z "${cuda_compiler_version+x}" || "${cuda_compiler_version}" == "None" ]]; then
if [[ "${CONDA_BUILD_CROSS_COMPILATION:-}" != "1" || "${CROSSCOMPILING_EMULATOR}" != "" ]]; then
    ctest --repeat until-pass:5
fi
fi
