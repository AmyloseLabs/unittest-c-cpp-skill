# Cortex-M tests on QEMU.  SPDX: MIT-0
# The compiler and QEMU are looked up in PATH and usual places; -DUT_GCC_DIR=<bin
# folder> and -DUT_QEMU=<program> override that.
set(CMAKE_SYSTEM_NAME Generic)
set(CMAKE_SYSTEM_PROCESSOR arm)
set(UT_TARGET cortex-m)
set(UT_CPU_FLAGS "-mcpu=cortex-m4 -mfpu=fpv4-sp-d16 -mfloat-abi=hard" CACHE STRING "CPU options")
set(UT_QEMU_MACHINE mps2-an386 CACHE STRING "QEMU -M value, see targets.md")
set(UT_GCC_DIR "" CACHE PATH "Folder of the cross compiler")
set(CMAKE_TRY_COMPILE_TARGET_TYPE STATIC_LIBRARY)
list(APPEND CMAKE_TRY_COMPILE_PLATFORM_VARIABLES UT_GCC_DIR UT_CPU_FLAGS UT_QEMU_MACHINE)

find_program(UT_GCC NAMES arm-none-eabi-gcc
  HINTS "${UT_GCC_DIR}" C:/msys64/ucrt64/bin C:/msys64/mingw64/bin)
if(NOT UT_GCC)
  message(FATAL_ERROR "No Cortex-M GCC found. Pass -DUT_GCC_DIR=<its bin folder>.")
endif()
string(REGEX REPLACE "gcc(\\.exe)?$" "g++\\1" ut_gxx "${UT_GCC}")
set(CMAKE_C_COMPILER "${UT_GCC}")
set(CMAKE_ASM_COMPILER "${UT_GCC}")
if(EXISTS "${ut_gxx}")
  set(CMAKE_CXX_COMPILER "${ut_gxx}")
endif()

foreach(lang C CXX ASM)
  set(CMAKE_${lang}_FLAGS_INIT "-mthumb ${UT_CPU_FLAGS}")
endforeach()
get_filename_component(ut_dir "${CMAKE_CURRENT_LIST_DIR}/../cortex-m" ABSOLUTE)
set(CMAKE_EXE_LINKER_FLAGS_INIT "-nostartfiles -T \"${ut_dir}/qemu.ld\"")
set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)

file(GLOB ut_tools "$ENV{USERPROFILE}/.unittest-c-cpp-skill/tools/*" "$ENV{HOME}/.unittest-c-cpp-skill/tools/*")
find_program(UT_QEMU NAMES qemu-system-arm HINTS "C:/Program Files/qemu" ${ut_tools})
if(UT_QEMU)
  set(CMAKE_CROSSCOMPILING_EMULATOR "${UT_QEMU};-M;${UT_QEMU_MACHINE};-display;none;-monitor;none;-serial;none;-semihosting-config;enable=on,target=native;-kernel")
endif()
