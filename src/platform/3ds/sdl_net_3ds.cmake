# SDL3_net 3.2.0 assumes IPv6 definitions and int32_t == int. libctru
# implements IPv4 only, and devkitARM's int32_t is long. Keep these changes
# in the build tree and fail configuration if the upstream source changes.
set(_sdl_net_source "${sdl3_net_SOURCE_DIR}/src/SDL_net.c")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${_sdl_net_source}")
file(READ "${_sdl_net_source}" _sdl_net_text)

macro(pk_sdl_net_replace old new)
    string(FIND "${_sdl_net_text}" "${old}" _sdl_net_match)
    if(_sdl_net_match EQUAL -1)
        message(FATAL_ERROR "Unsupported SDL3_net source: 3DS compatibility patch did not match")
    endif()
    string(REPLACE "${old}" "${new}" _sdl_net_text "${_sdl_net_text}")
endmacro()

pk_sdl_net_replace([=[#warning implement me for your platform.
static bool InitInterfaceChangeNotifications(void)]=] [=[/* 3DS uses the upstream fallback: interface enumeration and change notifications are unavailable. */
static bool InitInterfaceChangeNotifications(void)]=])
pk_sdl_net_replace([=[    struct sockaddr_in6 sa_in6;]=] [=[#if 0 /* libctru does not provide IPv6 */
    struct sockaddr_in6 sa_in6;]=])
pk_sdl_net_replace([=[    interface_rwlock = SDL_CreateRWLock();]=] [=[#endif
    interface_rwlock = SDL_CreateRWLock();]=])
pk_sdl_net_replace([=[        const int one = 1;
        if (ainfo->ai_family == AF_INET6) {
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=] [=[        setsockopt(handle, SOL_SOCKET, SO_REUSEADDR]=])
pk_sdl_net_replace([=[        if (ainfo->ai_family == AF_INET6) {
            const int one = 1;
            setsockopt(handle, IPPROTO_IPV6, IPV6_V6ONLY, (const char *) &one, sizeof (one));  // if this fails, oh well.
        }

        const int rc = bind(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen);]=] [=[        const int rc = pk_3ds_bind_datagram(handle, ainfo->ai_addr, (SockLen) ainfo->ai_addrlen, port);]=])
pk_sdl_net_replace([=[NET_DatagramSocket *NET_CreateDatagramSocket(NET_Address *addr, Uint16 port, SDL_PropertiesID props)]=] [=[extern int pk_3ds_bind_datagram(int handle, const struct sockaddr *addr, socklen_t len, unsigned int port);

NET_DatagramSocket *NET_CreateDatagramSocket(NET_Address *addr, Uint16 port, SDL_PropertiesID props)]=])
pk_sdl_net_replace([=[    const int reuseaddr = SDL_GetBooleanProperty(props, NET_PROP_DATAGRAM_SOCKET_REUSEADDR_BOOLEAN, true) ? 1 : 0;]=] [=[    const int reuseaddr = port && SDL_GetBooleanProperty(props, NET_PROP_DATAGRAM_SOCKET_REUSEADDR_BOOLEAN, true) ? 1 : 0;]=])
pk_sdl_net_replace([=[            } else if (ainfo->ai_family == AF_INET6) { // fake broadcast support via multicasting to all-nodes link-local group, ff02::1.]=] [=[#if 0 /* libctru does not provide IPv6 */
            } else if (ainfo->ai_family == AF_INET6) { // fake broadcast support via multicasting to all-nodes link-local group, ff02::1.]=])
pk_sdl_net_replace([=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
            }]=] [=[                setsockopt(handle, IPPROTO_IPV6, IPV6_MULTICAST_IF, (const char *) &ifidx, (SockLen) sizeof (ifidx));  // multicast sends go through the same interface.
#endif
            }]=])
pk_sdl_net_replace("int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, int timeoutms)" "int NET_WaitUntilStreamSocketDrained(NET_StreamSocket *sock, Sint32 timeoutms)")
pk_sdl_net_replace("int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, int timeoutms)" "int NET_WaitUntilInputAvailable(void **vsockets, int numsockets, Sint32 timeoutms)")

set(_sdl_net_patched "${CMAKE_CURRENT_BINARY_DIR}/sdl_net_3ds_patched.c")
file(WRITE "${_sdl_net_patched}" "/* Modified for libctru; generated from SDL3_net. */\n${_sdl_net_text}")
set_property(TARGET SDL3_net-static PROPERTY SOURCES "${_sdl_net_patched}")
set_source_files_properties("${_sdl_net_patched}"
    TARGET_DIRECTORY SDL3_net-static
    PROPERTIES COMPILE_DEFINITIONS "NET_Init=pk_sdl_net_init;NET_Quit=pk_sdl_net_quit;EAI_SYSTEM=-32000")
target_sources(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}/sdl_net_3ds.c")
target_include_directories(SDL3_net-static PRIVATE "${CMAKE_CURRENT_LIST_DIR}/include")
target_link_libraries(SDL3_net-static PUBLIC SDL3::SDL3 ctru)
