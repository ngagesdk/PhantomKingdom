#ifndef PK_SDL_NET_VITA_NATIVE_H
#define PK_SDL_NET_VITA_NATIVE_H

#include <netdb.h>
#include <poll.h>
#include <stddef.h>
#include <sys/socket.h>
#include <sys/types.h>

int pk_vita_socket(int, int, int);
int pk_vita_close(int);
int pk_vita_bind(int, const struct sockaddr *, socklen_t);
int pk_vita_connect(int, const struct sockaddr *, socklen_t);
int pk_vita_listen(int, int);
int pk_vita_accept(int, struct sockaddr *, socklen_t *);
int pk_vita_send(int, const void *, size_t);
int pk_vita_recv(int, void *, size_t);
int pk_vita_sendto(int, const void *, size_t, int, const struct sockaddr *, socklen_t);
int pk_vita_recvfrom(int, void *, size_t, int, struct sockaddr *, socklen_t *);
int pk_vita_setsockopt(int, int, int, const void *, socklen_t);
int pk_vita_getsockopt(int, int, int, void *, socklen_t *);
int pk_vita_nonblocking(int);
int pk_vita_poll(struct pollfd *, unsigned int, int);
int pk_vita_getaddrinfo(const char *, const char *, const struct addrinfo *, struct addrinfo **);
void pk_vita_freeaddrinfo(struct addrinfo *);
int pk_vita_getnameinfo(const struct sockaddr *, socklen_t, char *, socklen_t, char *, socklen_t, int);
int pk_vita_last_error(void);
int pk_vita_would_block(int);
char *pk_vita_error_string(int);

#endif
