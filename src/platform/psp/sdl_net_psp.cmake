# Keep PSP-specific SDL3_net adaptations in the build tree. Fail if upstream changes.
set(_sdl_net_source "${sdl3_net_SOURCE_DIR}/src/SDL_net.c")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_sdl_net_source}")
file(READ "${_sdl_net_source}" _sdl_net_text)
macro(pk_sdl_net_replace old new)
    string(FIND "${_sdl_net_text}" "${old}" _sdl_net_match)
    if(_sdl_net_match EQUAL -1)
        message(FATAL_ERROR "Unsupported SDL3_net source: PSP compatibility patch did not match")
    endif()
    string(REPLACE "${old}" "${new}" _sdl_net_text "${_sdl_net_text}")
endmacro()

pk_sdl_net_replace([=[#include <sys/types.h>
#include <sys/socket.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <net/if.h>
#include <netdb.h>
#include <errno.h>
#include <string.h>
#include <signal.h>
#include <poll.h>
#include <unistd.h>
#include <fcntl.h>]=] [=[#include "sdl_net_psp.h"]=])
pk_sdl_net_replace("    return errno;" "    return sceNetInetGetErrno();")
pk_sdl_net_replace("    return SDL_strdup(strerror(rc));" [=[    char msgbuf[64];
    SDL_snprintf(msgbuf, sizeof (msgbuf), "PSP socket error 0x%08x", (unsigned int) rc);
    return SDL_strdup(msgbuf);]=])
pk_sdl_net_replace("    return fcntl(handle, F_SETFL, fcntl(handle, F_GETFL, 0) | O_NONBLOCK);" [=[    const int one = 1;
    return setsockopt(handle, SOL_SOCKET, SO_NONBLOCK, &one, sizeof (one));]=])
pk_sdl_net_replace("    signal(SIGPIPE, SIG_IGN);" "    /* PSP sockets do not use SIGPIPE. */")
pk_sdl_net_replace([=[#warning implement me for your platform.
static bool InitInterfaceChangeNotifications(void)]=] [=[/* PSP uses the upstream interface-enumeration fallback. */
static bool InitInterfaceChangeNotifications(void)]=])
pk_sdl_net_replace("    struct sockaddr_in6 sa_in6;" "#if 0 /* PSP is IPv4 only */\n    struct sockaddr_in6 sa_in6;")
pk_sdl_net_replace("    interface_rwlock = SDL_CreateRWLock();" "#endif\n    interface_rwlock = SDL_CreateRWLock();")
pk_sdl_net_replace([=[        const int one = 1;
        if (ainfo->ai_family == AF_INET6) {
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=] [=[        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=])
pk_sdl_net_replace([=[        if (ainfo->ai_family == AF_INET6) {
            const int one = 1;
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        const int rc = bind(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen);]=] [=[        const int rc = bind(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen);]=])
pk_sdl_net_replace([=[            } else if (ainfo->ai_family == AF_INET6) { // fake broadcast support via multicasting to all-nodes link-local group, ff02::1.]=] [=[#if 0 /* PSP is IPv4 only */
            } else if (ainfo->ai_family == AF_INET6) { // fake broadcast support via multicasting to all-nodes link-local group, ff02::1.]=])
pk_sdl_net_replace([=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
            }]=] [=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
#endif
            }]=])
pk_sdl_net_replace([=[                        if (failed) {
                            int err = 0;
                            SockLen errsize = sizeof (err);
                            getsockopt(pfd->fd, SOL_SOCKET, SO_ERROR, (char*)&err, &errsize);
                            sock->stream.status = (NET_Status) SetSocketError("Socket failed to connect", err);
                        } else if (writable) {
                            sock->stream.status = NET_SUCCESS;
                            count_it = true;
                        }]=] [=[                        if (failed || writable) {
                            int err = 0;
                            SockLen errsize = sizeof (err);
                            if (getsockopt(pfd->fd, SOL_SOCKET, SO_ERROR, (char*)&err, &errsize) < 0) {
                                sock->stream.status = (NET_Status) SetLastSocketError("Socket failed to connect");
                            } else if (err) {
                                sock->stream.status = (NET_Status) SetSocketError("Socket failed to connect", err);
                            } else if (failed) {
                                SDL_SetError("Socket failed to connect");
                                sock->stream.status = NET_FAILURE;
                            } else {
                                sock->stream.status = NET_SUCCESS;
                                count_it = true;
                            }
                        }]=])
pk_sdl_net_replace("int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, int timeoutms)" "int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, Sint32 timeoutms)")
pk_sdl_net_replace("int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, int timeoutms)" "int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, Sint32 timeoutms)")

set(_sdl_net_patched "${CMAKE_CURRENT_BINARY_DIR}/sdl_net_psp_patched.c")
file(WRITE "${_sdl_net_patched}" "/* Modified for PSP; generated from SDL3_net. */\n${_sdl_net_text}")
set_property(TARGET SDL3_net-static PROPERTY SOURCES "${_sdl_net_patched}")
set_source_files_properties("${_sdl_net_patched}" TARGET_DIRECTORY SDL3_net-static
    PROPERTIES COMPILE_DEFINITIONS "NET_Init=pk_sdl_net_init;NET_Quit=pk_sdl_net_quit")
target_sources(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}/sdl_net_psp.c")
target_include_directories(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}")
target_link_libraries(SDL3_net-static PUBLIC pspnet_apctl pspnet_resolver pspnet_inet pspnet psputility)
