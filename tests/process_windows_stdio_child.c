#include <stdio.h>

int main(void) {
    char input[128];
    if (!fgets(input, sizeof(input), stdin)) return 4;
    fputs(input, stdout);
    fputs("child-error\n", stderr);
    return 23;
}
