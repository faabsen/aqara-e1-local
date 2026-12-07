/* aibus - talk to the Lumi local message bus (miio_agent-style unix socket, NUL-terminated JSON).
 * usage: aibus <socket_path> [-b bind_addr] [-w wait_s] ['<json>' ...]
 *   -b N : send {"method":"bind","address":N} first (like ai_bind)
 *   -w S : after sending, print everything received for S seconds (default 2; 0 = forever)
 * e.g. aibus /tmp/miio_agent.socket '{"method":"ai.event","params":{"name":"ai_write","value":{"res":"14.122.85","payload":{"value":1}}}}'
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <sys/select.h>
#include <sys/time.h>

static int sendmsg0(int fd, const char *s){
    size_t n = strlen(s) + 1;               /* include NUL terminator, like ai does */
    if (write(fd, s, n) != (ssize_t)n){ perror("write"); return -1; }
    printf(">> %s\n", s); fflush(stdout); return 0;
}

int main(int argc, char **argv){
    if (argc < 2){ fprintf(stderr,"usage: %s <socket> [-b addr] [-w secs] ['json' ...]\n", argv[0]); return 2; }
    const char *path = argv[1]; int bind_addr = -1, wait_s = 2, i = 2;
    for (; i < argc && argv[i][0] == '-'; i += 2){
        if (i + 1 >= argc) break;
        if (!strcmp(argv[i],"-b")) bind_addr = atoi(argv[i+1]);
        else if (!strcmp(argv[i],"-w")) wait_s = atoi(argv[i+1]);
    }
    struct sockaddr_un a; memset(&a,0,sizeof a); a.sun_family = AF_UNIX;
    strncpy(a.sun_path, path, sizeof a.sun_path - 1);
    /* the Lumi agent (/tmp/miio_agent.socket) is SOCK_SEQPACKET (see ai_perform); fall back to stream/dgram */
    int types[3] = { SOCK_SEQPACKET, SOCK_STREAM, SOCK_DGRAM }; const char *tn[3] = { "seqpacket","stream","dgram" };
    int fd = -1, t;
    for (t = 0; t < 3; t++){
        fd = socket(AF_UNIX, types[t], 0); if (fd < 0) continue;
        if (connect(fd,(struct sockaddr*)&a,sizeof a) == 0) break;
        perror(tn[t]); close(fd); fd = -1;
    }
    if (fd < 0){ fprintf(stderr,"could not connect to %s\n", path); return 1; }
    printf("connected to %s (%s)\n", path, tn[t]);
    if (bind_addr >= 0){ char b[96]; snprintf(b,sizeof b,"{\"method\":\"bind\",\"address\":%d}",bind_addr); sendmsg0(fd,b); }
    for (; i < argc; i++) sendmsg0(fd, argv[i]);
    char buf[8192]; size_t len = 0; struct timeval end, now; gettimeofday(&end,0); end.tv_sec += wait_s;
    for (;;){
        gettimeofday(&now,0); long ms = (end.tv_sec-now.tv_sec)*1000 + (end.tv_usec-now.tv_usec)/1000;
        if (wait_s > 0 && ms <= 0) break;
        fd_set r; FD_ZERO(&r); FD_SET(fd,&r); struct timeval tv = { ms/1000, (ms%1000)*1000 };
        if (select(fd+1,&r,0,0, wait_s > 0 ? &tv : NULL) <= 0) break;
        if (types[t] == SOCK_SEQPACKET){            /* one packet = one message (ha_master sends no NUL) */
            ssize_t n = read(fd, buf, sizeof buf - 1); if (n <= 0){ printf("(closed)\n"); break; }
            while (n > 0 && (buf[n-1] == 0 || buf[n-1] == '\n')) n--;
            buf[n] = 0; for (ssize_t k = 0; k < n; k++) if (!buf[k]) buf[k] = ' ';
            printf("<< %s\n", buf); fflush(stdout); continue;
        }
        ssize_t n = read(fd, buf+len, sizeof buf - 1 - len); if (n <= 0){ printf("(closed)\n"); break; }
        len += n; buf[len] = 0;
        char *p = buf, *z;                    /* print each NUL- or newline-terminated message */
        while ((z = memchr(p, 0, buf+len-p)) || (z = memchr(p,'\n',buf+len-p))){ *z = 0; if (*p){ printf("<< %s\n", p); fflush(stdout); } p = z+1; }
        len = buf+len-p; memmove(buf, p, len);
        if (len >= sizeof buf - 1){ buf[len]=0; printf("<< %s\n", buf); len = 0; }
    }
    if (len){ buf[len]=0; printf("<< %s\n", buf); }
    close(fd); return 0;
}
