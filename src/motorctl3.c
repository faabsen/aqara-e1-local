/* motorctl3 - Aqara Camera E1 /dev/mi_motor tool.
 * Adds the calls the stock `ai` daemon uses (decoded from bin/ai motor_ctrl jump table):
 *   init  -> _IO('m',2)  0x00006D02, arg = msg{x=0,y=0,span=5000,5000}   (ai action 8, run once at boot)
 *   stop  -> _IO('m',8)  0x00006D08, arg = 0                              (ai issues this before every action)
 *   pos   -> 0xC01C6D05  read current position into msg
 *   setpos-> 0xC0086D09  {int32 x,y}  (ai motor_reset_post: restore saved position)
 *   goto  -> 0xC01C6D01  async absolute move, app angles (x pan, y tilt), span 1000..10000
 *   cal   -> 0xC01C6D0C  SYNC backlash-compensated move (device step units) - NOT a plain move
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>

struct mi_motor_msg { int32_t x, y, x_step, y_step, span_x, span_y; uint8_t last_x_dir, last_y_dir, _pad[2]; };
struct mi_motor_status { int32_t h_active, h_direction, v_active, v_direction, x, y, x_step, y_step; };
struct mi_motor_pos { int32_t x, y; };

#define M_INIT   0x00006D02u
#define M_STOP   0x00006D08u
#define M_POS    0xC01C6D05u
#define M_STATUS 0xC0206D07u
#define M_SETPOS 0xC0086D09u
#define M_GOTO   0xC01C6D01u   /* nr1: async absolute move, app angles x,y, span = us/half-step */
#define M_CAL    0xC01C6D0Cu   /* nr12: SYNC backlash-compensated move; target = x_step/y_step (DEVICE units) unless a step field == 360 -> uses x,y (app units); dir 1 = approach from below (-10), 2 = from above (+10) */

static void pmsg(const char *t, struct mi_motor_msg *m){
    printf("%s x=%d y=%d x_step=%d y_step=%d span_x=%d span_y=%d xdir=%d ydir=%d\n", t,
           m->x,m->y,m->x_step,m->y_step,m->span_x,m->span_y,m->last_x_dir,m->last_y_dir);
}
static int usage(const char *p){
    fprintf(stderr,
      "usage: %s status | pos | stop\n"
      "       %s init [span=5000]\n"
      "       %s setpos <x> <y>\n"
      "       %s move <x> <y> [span=10000]          (nr1 absolute, app angles, async)\n"
      "       %s cal  <x> <y> [dir=1] [span=10000]  (nr12 backlash-compensated, app angles, blocks)\n"
      "       %s raw <x> <y> <x_step> <y_step> <span_x> <span_y> [xdir ydir]\n",p,p,p,p,p,p);
    return 2;
}

int main(int argc, char **argv){
    if (argc < 2) return usage(argv[0]);
    int fd = open("/dev/mi_motor", O_RDWR);
    if (fd < 0){ perror("open /dev/mi_motor"); return 1; }
    const char *c = argv[1];
    struct mi_motor_msg m; memset(&m,0,sizeof m);

    if (!strcmp(c,"status")){
        struct mi_motor_status s; memset(&s,0,sizeof s);
        if (ioctl(fd, M_STATUS, &s)<0){ perror("ioctl STATUS"); return 1; }
        printf("STATUS h_active=%d h_dir=%d v_active=%d v_dir=%d x=%d y=%d x_step=%d y_step=%d\n",
               s.h_active,s.h_direction,s.v_active,s.v_direction,s.x,s.y,s.x_step,s.y_step);
        return 0;
    }
    if (!strcmp(c,"pos")){
        if (ioctl(fd, M_POS, &m)<0){ perror("ioctl POS"); return 1; }
        pmsg("POS  ", &m); return 0;
    }
    if (!strcmp(c,"stop")){
        if (ioctl(fd, M_STOP, 0)<0){ perror("ioctl STOP"); return 1; }
        puts("STOP ok"); return 0;
    }
    if (!strcmp(c,"init")){
        int span = argc>2 ? atoi(argv[2]) : 5000;
        m.span_x = m.span_y = span;
        pmsg("INIT ", &m);
        if (ioctl(fd, M_INIT, &m)<0){ perror("ioctl INIT"); return 1; }
        puts("INIT ok (watch the camera: stock homes both axes to the end stops)"); return 0;
    }
    if (!strcmp(c,"setpos") && argc>=4){
        struct mi_motor_pos p = { atoi(argv[2]), atoi(argv[3]) };
        printf("SETPOS x=%d y=%d\n", p.x, p.y);
        if (ioctl(fd, M_SETPOS, &p)<0){ perror("ioctl SETPOS"); return 1; }
        puts("SETPOS ok"); return 0;
    }
    if (!strcmp(c,"move") && argc>=4){
        int span = argc>4 ? atoi(argv[4]) : 10000;
        m.x=atoi(argv[2]); m.y=atoi(argv[3]); m.span_x=m.span_y=span;
        pmsg("MOVE ", &m);
        if (ioctl(fd, M_GOTO, &m)<0){ perror("ioctl MOVE(nr1)"); return 1; }
        puts("MOVE ok"); return 0;
    }
    if (!strcmp(c,"cal") && argc>=4){
        int dir = argc>4 ? atoi(argv[4]) : 1, span = argc>5 ? atoi(argv[5]) : 10000;
        m.x=atoi(argv[2]); m.y=atoi(argv[3]); m.x_step=m.y_step=360; m.span_x=m.span_y=span;
        m.last_x_dir=m.last_y_dir=(uint8_t)dir;
        pmsg("CAL  ", &m);
        if (ioctl(fd, M_CAL, &m)<0){ perror("ioctl CAL(nr12)"); return 1; }
        puts("CAL ok (returned after motion finished)"); return 0;
    }
    if (!strcmp(c,"raw") && argc>=8){
        m.x=atoi(argv[2]); m.y=atoi(argv[3]); m.x_step=atoi(argv[4]); m.y_step=atoi(argv[5]);
        m.span_x=atoi(argv[6]); m.span_y=atoi(argv[7]);
        m.last_x_dir = argc>8?(uint8_t)atoi(argv[8]):0; m.last_y_dir = argc>9?(uint8_t)atoi(argv[9]):0;
        pmsg("RAW  ", &m);
        if (ioctl(fd, M_CAL, &m)<0){ perror("ioctl RAW(nr12)"); return 1; }
        puts("RAW(nr12) ok"); return 0;
    }
    return usage(argv[0]);
}
