/* motorctl - drive Aqara Camera E1 pan/tilt via /dev/mi_motor (SigmaStar mi_motor.ko)
 * ioctl ABI decoded from mi_motor.ko DWARF:
 *   MOVE   = _IOWR('m',12, struct mi_motor_msg)    = 0xC01C6D0C
 *   STATUS = _IOWR('m', 7, struct mi_motor_status) = 0xC0206D07
 * NOTE: angle units / absolute-vs-relative / valid ranges to be confirmed live.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>

struct mi_motor_msg {        /* 28 bytes */
    int32_t x, y;            /* target angles  */
    int32_t x_step, y_step;
    int32_t span_x, span_y;  /* time */
    uint8_t last_x_dir, last_y_dir;
    uint8_t _pad[2];
};
struct mi_motor_status {     /* 32 bytes */
    int32_t h_active, h_direction, v_active, v_direction;
    int32_t x, y, x_step, y_step;
};
#define MOTOR_MOVE   0xC01C6D0Cu
#define MOTOR_STATUS 0xC0206D07u
#define DEV "/dev/mi_motor"

int main(int argc, char **argv){
    int fd = open(DEV, O_RDWR);
    if (fd < 0){ perror("open " DEV); return 1; }
    if (argc>=2 && !strcmp(argv[1],"status")){
        struct mi_motor_status s; memset(&s,0,sizeof s);
        if (ioctl(fd, MOTOR_STATUS, &s)<0){ perror("ioctl STATUS"); return 1; }
        printf("h_active=%d h_dir=%d v_active=%d v_dir=%d x=%d y=%d x_step=%d y_step=%d\n",
               s.h_active,s.h_direction,s.v_active,s.v_direction,s.x,s.y,s.x_step,s.y_step);
        return 0;
    }
    if (argc>=4 && !strcmp(argv[1],"move")){
        struct mi_motor_msg m; memset(&m,0,sizeof m);
        m.x=atoi(argv[2]); m.y=atoi(argv[3]);
        m.span_x = argc>4?atoi(argv[4]):400;
        m.span_y = argc>5?atoi(argv[5]):400;
        if (ioctl(fd, MOTOR_MOVE, &m)<0){ perror("ioctl MOVE"); return 1; }
        printf("move x=%d y=%d span_x=%d span_y=%d OK\n",m.x,m.y,m.span_x,m.span_y);
        return 0;
    }
    fprintf(stderr,"usage: %s status | move <x> <y> [span_x] [span_y]\n", argv[0]);
    return 2;
}
