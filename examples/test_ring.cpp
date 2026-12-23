// SPDX: MIT-0
#define UT_IMPLEMENTATION
#include "ut.h"
#include "ring.hpp"
UT_TEST(empty_pop_fails) { Ring<int, 2> r; int v = 7; UT_FALSE(r.pop(v)); UT_EQ_INT(v, 7); }
UT_TEST(full_push_fails) { Ring<int, 2> r; UT_TRUE(r.push(1)); UT_TRUE(r.push(2)); UT_FALSE(r.push(3)); UT_EQ_INT(r.size(), 2); }
UT_TEST(fifo_wraps) {
    Ring<int, 2> r; int v = 0;
    r.push(1); r.push(2);
    UT_REQUIRE(r.pop(v)); UT_EQ_INT(v, 1);
    UT_TRUE(r.push(3));
    UT_REQUIRE(r.pop(v)); UT_EQ_INT(v, 2);
    UT_REQUIRE(r.pop(v)); UT_EQ_INT(v, 3);
}
int main() { UT_RUN(empty_pop_fails); UT_RUN(full_push_fails); UT_RUN(fifo_wraps); return ut_finish(); }
