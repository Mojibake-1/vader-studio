#pragma once
#include <stdint.h>
typedef struct FDLink FDLink;
// 1 = Xbox input (white), 2 = vendor configuration (blue).
int fd_count(int mode);
FDLink *fd_open(int mode, int record_buttons);
int fd_send(FDLink *link, const uint8_t *bytes, int count);
int fd_receive(FDLink *link, uint8_t *bytes, int capacity, int timeout_ms);
void fd_drain(FDLink *link);
void fd_close(FDLink *link);
int fd_white_authorize(const char *helper, int *status);
int fd_white_exchange(int fd, const uint8_t *request, uint8_t *response, int wait_ms);
