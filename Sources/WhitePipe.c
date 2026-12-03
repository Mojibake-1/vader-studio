#include "HIDBridge.h"
#include <Security/Authorization.h>
#include <Security/AuthorizationTags.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

/* The child can operate on one USB gamepad. No daemon or service is installed. */
int fd_white_authorize(const char *helper, int *status) {
    AuthorizationRef auth=NULL;
    *status=AuthorizationCreate(NULL,kAuthorizationEmptyEnvironment,0,&auth);
    if (*status!=errAuthorizationSuccess) return -1;
    AuthorizationItem item={kAuthorizationRightExecute,strlen(helper),(void *)helper,0};
    AuthorizationRights rights={1,&item};
    *status=AuthorizationCopyRights(auth,&rights,kAuthorizationEmptyEnvironment,
            kAuthorizationFlagInteractionAllowed|kAuthorizationFlagExtendRights|kAuthorizationFlagPreAuthorize,NULL);
    FILE *stream=NULL;
    if (*status==errAuthorizationSuccess) {
        char *argv[]={"--stdio",NULL};
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        *status=AuthorizationExecuteWithPrivileges(auth,helper,0,argv,&stream);
#pragma clang diagnostic pop
    }
    AuthorizationFree(auth,0);
    if (*status || !stream) return -1;
    int fd=fcntl(fileno(stream),F_DUPFD_CLOEXEC,3);
    fclose(stream);
    if (fd>=0) {int yes=1;setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,sizeof(yes));}
    return fd;
}

int fd_white_exchange(int fd, const uint8_t *request, uint8_t *response, int wait_ms) {
    if (request) {
        size_t done=0;
        while (done<18) {
            ssize_t n=write(fd,request+done,18-done);
            if (n<0 && errno==EINTR) continue;
            if (n<=0) return -1;
            done+=(size_t)n;
        }
    }
    size_t done=0;
    while (done<65) {
        struct pollfd p={fd,POLLIN,0};
        int ok=poll(&p,1,wait_ms);
        if (ok<0 && errno==EINTR) continue;
        if (ok<=0) return -1;
        ssize_t n=read(fd,response+done,65-done);
        if (n<0 && errno==EINTR) continue;
        if (n<=0) return -1;
        done+=(size_t)n;
    }
    return 0;
}
