/* motorctl2 - probe Aqara Camera E1 pan/tilt via /dev/mi_motor
 * Adds a 'raw' command that sets EVERY field of mi_motor_msg, so we can
 * learn whether motion is driven by x_step (steps) or x (angle), and how
 * direction/sign work. Based on the DWARF-decoded ABI.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>

struct mi_motor_msg {        /* 28 bytes */
    int32_t x, y;
    int32_t x_step, y_step;
    int32_t span_x, span_y;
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

static int do_status(int fd){
    struct mi_motor_status s; memset(&s,0,sizeof s);
    if (ioctl(fd, MOTOR_STATUS, &s)<0){ perror("ioctl STATUS"); return 1; }
    printf("STATUS h_active=%d h_dir=%d v_active=%d v_dir=%d x=%d y=%d x_step=%d y_step=%d\n",
           s.h_active,s.h_direction,s.v_active,s.v_direction,s.x,s.y,s.x_step,s.y_step);
    return 0;
}

int main(int argc, char **argv){
    int fd = open(DEV, O_RDWR);
    if (fd < 0){ perror("open " DEV); return 1; }

    if (argc>=2 && !strcmp(argv[1],"status")) return do_status(fd);

    /* raw x y x_step y_step span_x span_y [xdir ydir] */
    if (argc>=8 && !strcmp(argv[1],"raw")){
        struct mi_motor_msg m; memset(&m,0,sizeof m);
        m.x=atoi(argv[2]); m.y=atoi(argv[3]);
        m.x_step=atoi(argv[4]); m.y_step=atoi(argv[5]);
        m.span_x=atoi(argv[6]); m.span_y=atoi(argv[7]);
        m.last_x_dir = argc>8?(uint8_t)atoi(argv[8]):0;
        m.last_y_dir = argc>9?(uint8_t)atoi(argv[9]):0;
        printf("SEND  x=%d y=%d x_step=%d y_step=%d span_x=%d span_y=%d xdir=%d ydir=%d\n",
               m.x,m.y,m.x_step,m.y_step,m.span_x,m.span_y,m.last_x_dir,m.last_y_dir);
        if (ioctl(fd, MOTOR_MOVE, &m)<0){ perror("ioctl MOVE"); return 1; }
        printf("ioctl MOVE returned OK\n");
        return 0;
    }

    fprintf(stderr,
      "usage: %s status\n"
      "       %s raw <x> <y> <x_step> <y_step> <span_x> <span_y> [xdir ydir]\n", argv[0],argv[0]);
    return 2;
}
