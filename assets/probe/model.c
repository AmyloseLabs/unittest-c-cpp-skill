/* Data model of the compiler. Two ways to use it:
 *  run:          prints one line
 *  compile only: cl6x -c -DUT_IS_CHAR_BIT=8 -DUT_IS_POINTER=4 model.c
 *                an error at one of the ut_is_ lines means "no". Works with any C89 compiler.
 * SPDX: MIT-0 */
#include <limits.h>
#ifdef UT_IS_CHAR_BIT
typedef char ut_is_char_bit[(CHAR_BIT == UT_IS_CHAR_BIT) ? 1 : -1];
#endif
#ifdef UT_IS_INT
typedef char ut_is_int[(sizeof(int) == UT_IS_INT) ? 1 : -1];
#endif
#ifdef UT_IS_LONG
typedef char ut_is_long[(sizeof(long) == UT_IS_LONG) ? 1 : -1];
#endif
#ifdef UT_IS_POINTER
typedef char ut_is_pointer[(sizeof(void *) == UT_IS_POINTER) ? 1 : -1];
#endif
#ifdef UT_IS_CHAR_SIGNED
typedef char ut_is_char_signed[((CHAR_MIN < 0) == UT_IS_CHAR_SIGNED) ? 1 : -1];
#endif
#ifdef UT_MODEL_PRINT
#include <stdio.h>
int main(void) {
    unsigned one = 1;
    printf("char%d,int%d,long%d,ptr%d,%s,%s\n", CHAR_BIT, (int)sizeof(int), (int)sizeof(long), (int)sizeof(void *),
           *(unsigned char *)&one ? "little" : "big", CHAR_MIN < 0 ? "schar" : "uchar");
    return 0;
}
#else
int ut_model_dummy;
#endif
