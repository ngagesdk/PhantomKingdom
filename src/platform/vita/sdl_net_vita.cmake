# SDL3_net 3.2.0: use isolated native SceNet sockets and IPv4 resolution.
# Generate the adjusted upstream source in the build tree.
if(NOT TARGET SDL3_net-static OR SDLNET_STUB_ONLY)
    message(FATAL_ERROR "Vita SDL3_net backend requires the non-stub static target")
endif()
set(_pk_vita_net_source "${sdl3_net_SOURCE_DIR}/src/SDL_net.c")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_pk_vita_net_source}")
file(READ "${_pk_vita_net_source}" _pk_vita_net_text)
macro(pk_vita_net_replace old new)
    string(FIND "${_pk_vita_net_text}" "${old}" _pk_vita_match)
    if(_pk_vita_match EQUAL -1)
        message(FATAL_ERROR "Unsupported SDL3_net source: Vita compatibility patch did not match")
    endif()
    string(REPLACE "${old}" "${new}" _pk_vita_net_text "${_pk_vita_net_text}")
endmacro()
pk_vita_net_replace("#include <net/if.h>" "/* VitaSDK has no net/if.h. */")
pk_vita_net_replace([=[#include <fcntl.h>]=] [=[#include <fcntl.h>
#include "sdl_net_vita_native.h"
#define socket pk_vita_socket
#define close pk_vita_close
#define bind pk_vita_bind
#define connect pk_vita_connect
#define listen pk_vita_listen
#define accept pk_vita_accept
#define write pk_vita_send
#define read pk_vita_recv
#define sendto pk_vita_sendto
#define recvfrom pk_vita_recvfrom
#define setsockopt pk_vita_setsockopt
#define getsockopt pk_vita_getsockopt
#define poll pk_vita_poll
#define getaddrinfo pk_vita_getaddrinfo
#define freeaddrinfo pk_vita_freeaddrinfo
#define getnameinfo pk_vita_getnameinfo
]=])
pk_vita_net_replace("    return errno;" "    return pk_vita_last_error();")
pk_vita_net_replace("    return SDL_strdup(strerror(rc));" "    return pk_vita_error_string(rc);")
pk_vita_net_replace("    return fcntl(handle, F_SETFL, fcntl(handle, F_GETFL, 0) | O_NONBLOCK);" "    return pk_vita_nonblocking(handle);")
pk_vita_net_replace("    return ((err == EWOULDBLOCK) || (err == EAGAIN) || (err == EINPROGRESS));" "    return pk_vita_would_block(err);")
pk_vita_net_replace("    signal(SIGPIPE, SIG_IGN);" "    /* SceNet does not deliver SIGPIPE. */")
pk_vita_net_replace("#warning implement me for your platform." "/* Vita has no interface enumeration or change notifications here. */")
pk_vita_net_replace("    struct sockaddr_in6 sa_in6;" "#if 0 /* Vita supports IPv4 only. */\n    struct sockaddr_in6 sa_in6;")
pk_vita_net_replace("    interface_rwlock = SDL_CreateRWLock();" "#endif\n    interface_rwlock = SDL_CreateRWLock();")
pk_vita_net_replace([=[        const int one = 1;
        if (ainfo->ai_family == AF_INET6) {
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=] [=[        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=])
pk_vita_net_replace([=[        if (ainfo->ai_family == AF_INET6) {
            const int one = 1;
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        const int rc = bind(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen);]=] [=[        const int rc = bind(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen);]=])
pk_vita_net_replace([=[            } else if (ainfo->ai_family == AF_INET6) { // fake broadcast support via multicasting to all-nodes link-local group, ff02::1.]=] [=[#if 0
            } else if (ainfo->ai_family == AF_INET6) { // IPv6 is unavailable on Vita.
]=])
pk_vita_net_replace([=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
            }]=] [=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
#endif
            }]=])
# Do not request IPv6 from the IPv4-only resolver for wildcard or host lookups.
pk_vita_net_replace("static NET_Status ResolveAddress(NET_Address *addr)" "extern int pk_vita_resolve(const char *, const struct addrinfo *, struct addrinfo **);\n\nstatic NET_Status ResolveAddress(NET_Address *addr)")
pk_vita_net_replace("    rc = getaddrinfo(addr->hostname, NULL, NULL, &ainfo);" "    struct addrinfo hints;\n    SDL_zero(hints);\n    hints.ai_family = AF_INET;\n    hints.ai_socktype = SOCK_STREAM;\n    rc = pk_vita_resolve(addr->hostname, &hints, &ainfo);")
pk_vita_net_replace("        addr->errstr = CreateGetAddrInfoErrorString(rc);\n        return NET_FAILURE;  // error" "        addr->errstr = SDL_strdup(SDL_GetError());\n        return NET_FAILURE;  // error")
pk_vita_net_replace("    hints.ai_family = ainfo ? ainfo->ai_family : AF_UNSPEC;" "    hints.ai_family = ainfo ? ainfo->ai_family : AF_INET;")
pk_vita_net_replace([=[    sock->allow_broadcast = SDL_GetBooleanProperty(props, NET_PROP_DATAGRAM_SOCKET_ALLOW_BROADCAST_BOOLEAN, false);

    const int bcast = sock->allow_broadcast ? 1 : 0;]=] [=[    sock->allow_broadcast = SDL_GetBooleanProperty(props, NET_PROP_DATAGRAM_SOCKET_ALLOW_BROADCAST_BOOLEAN, false);
    if (sock->allow_broadcast) {
        freeaddrinfo(addrwithport);
        SDL_free(sock);
        SDL_SetError("Broadcast is unavailable on Vita");
        return NULL;
    }

    const int bcast = 0;]=])
pk_vita_net_replace([=[                        if (failed) {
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
pk_vita_net_replace("int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, int timeoutms)" "int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, Sint32 timeoutms)")
pk_vita_net_replace("int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, int timeoutms)" "int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, Sint32 timeoutms)")
set(_pk_vita_net_generated "${CMAKE_CURRENT_BINARY_DIR}/sdl_net_vita_patched.c")
file(WRITE "${_pk_vita_net_generated}" "/* Altered for Vita, generated from SDL3_net. */\n${_pk_vita_net_text}")
set_property(TARGET SDL3_net-static PROPERTY SOURCES "${_pk_vita_net_generated}")
set_source_files_properties("${_pk_vita_net_generated}" TARGET_DIRECTORY SDL3_net-static PROPERTIES
    COMPILE_DEFINITIONS "NET_Init=pk_vita_sdl_net_init;NET_Quit=pk_vita_sdl_net_quit")
target_sources(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}/sdl_net_vita.c" "${CMAKE_CURRENT_LIST_DIR}/sdl_net_vita_native.c")
target_include_directories(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}")
target_link_libraries(SDL3_net-static PUBLIC SDL3::SDL3 SceNet_stub SceNetCtl_stub SceSysmodule_stub)
