#!/usr/bin/env bash

set -ex

# GCC's pre-RA scheduler (on by default for aarch64, off for x86) runs for hours
# on libxc's huge straight-line maple2c kernels at MAXORDER=4 and eventually OOMs.
# CFLAGS reaches the CPU build; CXXFLAGS reaches the host side of nvcc in the CUDA
# build, so this must come before NVCFLAGS is assembled below.
if [[ "$target_platform" == "linux-aarch64" ]]; then
  CFLAGS="${CFLAGS} -fno-schedule-insns"
  CXXFLAGS="${CXXFLAGS} -fno-schedule-insns"
fi

# disable -fno-plt due to https://bugs.llvm.org/show_bug.cgi?id=51863 due to some GCC bug
if [[ "$target_platform" == "linux-ppc64le" ]]; then
  CFLAGS="$(echo $CFLAGS | sed 's/-fno-plt //g')"
  CXXFLAGS="$(echo $CXXFLAGS | sed 's/-fno-plt //g')"
fi

if [[ -n "${cuda_compiler_version+x}" && "${cuda_compiler_version}" != "None" ]]; then
    NVCC="$(command -v nvcc)"
    # SASS for all but highest compute capacity (-real). PTX IR for highest, so newer GPUs can JIT.
    # The SASS/PTX strategy plus --compress-mode=size keeps libxc.so under the 2 GB relocation limit.
    CMAKE_ARGS="${CMAKE_ARGS} -DCMAKE_CUDA_ARCHITECTURES='80-real;100-real;120'"
    NVCFLAGS="-O3 -std=c++17 --compress-mode=size --compiler-options ${CXXFLAGS// /,}"
    ENABLE_CUDA=ON
    DERIV=4
else
    NVCFLAGS=""
    ENABLE_CUDA=OFF
    DERIV=4
fi

# Bound parallelism where the runner is small for libxc's heavy kernels: aarch64
# (native, 16 GB) and the nvcc lanes. Elsewhere use the default.
if [[ "$target_platform" == "linux-aarch64" || "${ENABLE_CUDA}" == "ON" || "$(uname)" == "Darwin" ]]; then
  export CMAKE_BUILD_PARALLEL_LEVEL=2
fi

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
  -DENABLE_FORTRAN=ON \
  -DENABLE_CUDA=${ENABLE_CUDA} \
  -DENABLE_XHOST=OFF \
  -DBUILD_TESTING=ON \
  -DMAXORDER=${DERIV}

# These two kernels each need ~4-6 GB to compile at MAXORDER=4: build them first,
# one at a time, so they never share the runner with each other.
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
