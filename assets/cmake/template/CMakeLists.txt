# Unit tests as a CMake project of their own; the product's CMake files stay untouched.
#   cmake --preset pc && cmake --build --preset pc && ctest --preset pc
cmake_minimum_required(VERSION 3.15)
project(unit_tests C CXX)
include(ut/cmake/ut.cmake)

# One line per module: the test file plus only the product sources it needs.
# ut_add_test(filter SOURCES test_filter.c ../../src/filter.c INCLUDES ../../include)

# Assembly runs only on its own CPU:
# if(UT_TARGET STREQUAL "rv32")
#   ut_add_test(filter_asm SOURCES test_filter_asm.c ../../src/filter.c ../../src/filter_rv32.S INCLUDES ../../include)
# endif()
