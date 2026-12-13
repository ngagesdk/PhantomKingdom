cmake_minimum_required(VERSION 3.24)

project(PhantomKingdom
    VERSION 1.10.0
    DESCRIPTION "Clean-room style C99 reimplementation of the Pocket Kingdom engine (bring your own game data)"
    LANGUAGES C)

# C99 is applied to this project's targets only (pk_set_c99 below), never
# globally: SDL3_net needs POSIX/GNU declarations that -std=c99 would hide.
function(pk_set_c99 target)
    set_target_properties(${target} PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS OFF)
endfunction()

option(PK_BUILD_TESTS     "Build the unit tests"                    ON)
option(PK_USE_SYSTEM_SDL  "Use an installed SDL3/SDL3_net instead of FetchContent" OFF)
option(PK_WARNINGS_AS_ERRORS "Treat compiler warnings as errors"    OFF)
option(PK_ENABLE_ASSET_VIEWER "Build the port-only asset viewer (--viewer)" OFF)
# Debug builds (also the Android debug APK) unlock the N-Gage Arena entry on
# the title screen without the progress the original asks for, for testing
# online play. Release builds keep the original rule.
option(PK_DEBUG_UNLOCK_ARENA "Unlock N-Gage Arena in Debug builds"     ON)

set(PK_SDL3_TAG     "release-3.4.8" CACHE STRING "SDL3 git tag fetched by FetchContent")
set(PK_SDL3NET_TAG  "release-3.2.0"  CACHE STRING "SDL3_net git tag fetched by FetchContent")

include(FetchContent)

if(NINTENDO_3DS)
    # devkitPro's toolchain and SDL use different names for this platform.
    set(N3DS TRUE)
endif()
if((NINTENDO_3DS OR PSP OR VITA) AND PK_USE_SYSTEM_SDL)
    message(FATAL_ERROR "This platform's SDL3_net compatibility layer requires the fetched SDL3_net source")
endif()

if(PK_USE_SYSTEM_SDL)
    find_package(SDL3 REQUIRED CONFIG)
    find_package(SDL3_net REQUIRED CONFIG)
else()
    if(ANDROID)
        # SDL3 as libSDL3.so next to libmain.so: the two libraries SDL's
        # Java activity loads (android/)
        set(SDL_SHARED ON  CACHE BOOL "" FORCE)
        set(SDL_STATIC OFF CACHE BOOL "" FORCE)
    else()
        set(SDL_SHARED OFF CACHE BOOL "" FORCE)
        set(SDL_STATIC ON  CACHE BOOL "" FORCE)
    endif()
    if(IOS)
        # The iOS app (ios/) needs neither the camera nor Bluetooth
        # controllers through HIDAPI (no privacy prompts for them); game
        # controllers still work through Apple's GameController framework.
        # Rendering is Metal.
        set(SDL_CAMERA   OFF CACHE BOOL "" FORCE)
        set(SDL_HIDAPI   OFF CACHE BOOL "" FORCE)
        set(SDL_OPENGLES OFF CACHE BOOL "" FORCE)
    endif()
    set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
    set(SDL_TESTS OFF CACHE BOOL "" FORCE)
    set(SDL_EXAMPLES OFF CACHE BOOL "" FORCE)
    FetchContent_Declare(SDL3
        GIT_REPOSITORY https://github.com/libsdl-org/SDL.git
        GIT_TAG        ${PK_SDL3_TAG}
        GIT_SHALLOW    TRUE
        GIT_PROGRESS   TRUE)
    FetchContent_MakeAvailable(SDL3)

    set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
    set(SDLNET_INSTALL OFF CACHE BOOL "" FORCE)
    set(SDLNET_SAMPLES OFF CACHE BOOL "" FORCE)
    if(NINTENDO_3DS OR PSP OR VITA)
        # These SDKs do not provide the POSIX interface enumeration APIs.
        set(HAVE_GETIFADDRS FALSE)
    endif()
    FetchContent_Declare(SDL3_net
        GIT_REPOSITORY https://github.com/libsdl-org/SDL_net.git
        GIT_TAG        ${PK_SDL3NET_TAG}
        GIT_SHALLOW    TRUE
        GIT_PROGRESS   TRUE)
    FetchContent_MakeAvailable(SDL3_net)
    if(NINTENDO_3DS)
        include(src/platform/3ds/sdl_net_3ds.cmake)
    elseif(PSP)
        include(src/platform/psp/sdl_net_psp.cmake)
    elseif(VITA)
        include(src/platform/vita/sdl_net_vita.cmake)
    endif()
endif()

# ---------------------------------------------------------------------------
# Engine library: everything except main(), so tests can link it.
# ---------------------------------------------------------------------------
set(PK_CORE_SOURCES
    src/core/pk_log.c
    src/core/pk_fs.c
    src/core/pk_blowfish.c
    src/core/pk_text.c
    src/core/pk_rand.c
    src/core/pk_app.c
    src/core/pk_reset.c
    src/gfx/pk_mbm.c
    src/gfx/pk_gfx.c
    src/gfx/pk_font.c
    src/audio/pk_audio.c
    src/input/pk_input.c
    src/input/pk_haptics.c
    src/engine/pk_object.c
    src/engine/pk_textq.c
    src/engine/pk_game.c
    src/game/pk_data.c
    src/game/pk_world.c
    src/game/pk_scenes.c
    src/game/scene_boot.c
    src/game/scene_opening.c
    src/game/scene_field.c
    src/game/scene_shop.c
    src/game/scene_form.c
    src/game/scene_lists.c
    src/game/scene_map.c
    src/game/pk_battle.c
    src/game/pk_battle_unit.c
    src/game/ui_dialog.c
    src/game/pk_rules.c
    src/game/pk_help.c
    src/game/pk_pause.c
    src/game/scene_list.c
    src/game/scene_lab.c
    src/game/scene_ending.c
    src/game/scene_quest.c
    src/game/scene_attract.c
    src/game/scene_arena.c
    src/game/scene_auction.c
    src/game/scene_viewer.c
    src/net/pk_identity.c
    src/net/pk_snap.c
    src/net/pk_online.c
    src/net/pk_arena.c
    src/net/pk_presence.c
    src/platform/pk_platform.c
    src/platform/pk_play_games.c
    src/platform/pk_host.c
)

add_library(pkcore STATIC ${PK_CORE_SOURCES})
target_include_directories(pkcore PUBLIC src)
pk_set_c99(pkcore)
if(PK_ENABLE_ASSET_VIEWER)
    target_compile_definitions(pkcore PUBLIC PK_ENABLE_ASSET_VIEWER=1)
endif()
# Fallback for runs from an IDE or the build tree: the font files in the
# source tree. Release packages carry assets/ next to the executable.
target_compile_definitions(pkcore PRIVATE PK_SOURCE_ASSETS_DIR="${CMAKE_CURRENT_SOURCE_DIR}/assets")
target_link_libraries(pkcore PUBLIC SDL3::SDL3 SDL3_net::SDL3_net)
if(PK_DEBUG_UNLOCK_ARENA)
    target_compile_definitions(pkcore PRIVATE $<$<CONFIG:Debug>:PK_DEBUG_UNLOCK_ARENA=1>)
endif()

if(MSVC)
    target_compile_options(pkcore PRIVATE /W4)
    target_compile_definitions(pkcore PUBLIC _CRT_SECURE_NO_WARNINGS)
    if(PK_WARNINGS_AS_ERRORS)
        target_compile_options(pkcore PRIVATE /WX)
    endif()
else()
    target_compile_options(pkcore PRIVATE -Wall -Wextra -Wshadow -Wstrict-prototypes -Wno-unused-parameter)
    if(PK_WARNINGS_AS_ERRORS)
        target_compile_options(pkcore PRIVATE -Werror)
    endif()
endif()

if(WIN32)
    target_link_libraries(pkcore PUBLIC bcrypt)
endif()
if(PSP)
    target_link_libraries(pkcore PUBLIC pspopenpsid)
elseif(VITA)
    target_link_libraries(pkcore PUBLIC SceLibKernel_stub)
endif()

if(NINTENDO_3DS OR PSP OR VITA)
    # Console cloud saves share the PhantomLink archive/sync logic and use
    # libcurl so HTTPS certificate validation is consistent across systems.
    find_path(PK_CURL_INCLUDE curl/curl.h REQUIRED)
    find_path(PK_ZLIB_INCLUDE zlib.h REQUIRED)
    if(VITA)
        # curl and OpenSSL depend on VitaSDK's static pthread implementation.
        foreach(_lib curl ssl crypto z zstd pthread)
            find_library(PK_LIB_${_lib} ${_lib} REQUIRED)
            list(APPEND PK_CLOUD_LIBS ${PK_LIB_${_lib}})
        endforeach()
    else()
        foreach(_lib curl mbedtls mbedx509 mbedcrypto z)
            find_library(PK_LIB_${_lib} ${_lib} REQUIRED)
            list(APPEND PK_CLOUD_LIBS ${PK_LIB_${_lib}})
        endforeach()
    endif()
    target_sources(pkcore PRIVATE src/net/pk_cloud.c src/platform/pk_cloud_curl.c)
    if(NINTENDO_3DS)
        target_sources(pkcore PRIVATE src/platform/3ds/pk_arena_config.c)
    endif()
    target_include_directories(pkcore PRIVATE ${PK_CURL_INCLUDE} ${PK_ZLIB_INCLUDE})
    target_compile_definitions(pkcore PUBLIC PK_CLOUD_SAVE=1)
    if(PSP)
        target_link_libraries(pkcore PUBLIC ${PK_CLOUD_LIBS} pspnet_inet pspnet_resolver pspnet)
    elseif(VITA)
        target_link_libraries(pkcore PUBLIC ${PK_CLOUD_LIBS} SceNet_stub)
    else()
        target_link_libraries(pkcore PUBLIC ${PK_CLOUD_LIBS} ctru)
    endif()
endif()

if(IOS)
    # The iOS app (ios/) owns the process and starts the game itself: it
    # links pkmain (main.c as pk_embedded_main(), PK_EMBEDDED_MAIN), pkcore,
    # SDL3 and SDL3_net as static libraries (ios/scripts/build-engine.sh).
    # The font files are copied into the app bundle by the Xcode project.
    add_library(pkmain STATIC src/main.c)
    target_compile_definitions(pkmain PRIVATE PK_EMBEDDED_MAIN=1)
    target_link_libraries(pkmain PRIVATE pkcore)
    pk_set_c99(pkmain)
    return()
endif()

if(ANDROID)
    # SDL's Java activity loads libmain.so and calls SDL_main (android/);
    # the font files go into the APK's assets.
    add_library(main SHARED src/main.c)
    target_link_libraries(main PRIVATE pkcore)
    pk_set_c99(main)
    return()
endif()

add_executable(PhantomKingdom src/main.c src/icon.rc)
target_link_libraries(PhantomKingdom PRIVATE pkcore)
pk_set_c99(PhantomKingdom)
if(WIN32)
    set_target_properties(PhantomKingdom PROPERTIES WIN32_EXECUTABLE ON)
endif()
if(PSP)
    create_pbp_file(TARGET PhantomKingdom TITLE "Pocket Kingdom")
endif()

# Ship assets/ (the font files) next to the executable.
add_custom_command(TARGET PhantomKingdom POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_directory
            "${CMAKE_CURRENT_SOURCE_DIR}/assets" "$<TARGET_FILE_DIR:PhantomKingdom>/assets"
    COMMENT "Copying assets")

include(GNUInstallDirs)
install(TARGETS PhantomKingdom RUNTIME DESTINATION .)
install(DIRECTORY assets/ DESTINATION assets)
install(FILES README.md LICENSE.md docs/THIRD_PARTY.md DESTINATION .)

if(PK_BUILD_TESTS)
    enable_testing()
    add_executable(pk_tests tests/test_main.c)
    target_link_libraries(pk_tests PRIVATE pkcore)
    pk_set_c99(pk_tests)
    add_test(NAME pk_tests COMMAND pk_tests)
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        add_executable(pk_net_3ds_tests tests/test_net_3ds.c)
        target_include_directories(pk_net_3ds_tests PRIVATE tests/3ds_stub)
        set_target_properties(pk_net_3ds_tests PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS ON)
        add_test(NAME pk_net_3ds_tests COMMAND pk_net_3ds_tests)
        add_executable(pk_net_psp_tests tests/test_net_psp.c)
        target_include_directories(pk_net_psp_tests PRIVATE tests/psp_stub tests/3ds_stub)
        set_target_properties(pk_net_psp_tests PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS ON)
        add_test(NAME pk_net_psp_tests COMMAND pk_net_psp_tests)
        add_executable(pk_net_vita_tests
            src/platform/vita/tests/test_sdl_net_vita.c
            src/platform/vita/tests/vita_native_mock.c
            src/platform/vita/sdl_net_vita_native.c)
        target_include_directories(pk_net_vita_tests PRIVATE src/platform/vita/tests/stubs
            "$<TARGET_PROPERTY:SDL3::SDL3,INTERFACE_INCLUDE_DIRECTORIES>"
            "$<TARGET_PROPERTY:SDL3_net::SDL3_net,INTERFACE_INCLUDE_DIRECTORIES>")
        target_compile_definitions(pk_net_vita_tests PRIVATE _DEFAULT_SOURCE)
        set_target_properties(pk_net_vita_tests PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED ON C_EXTENSIONS ON)
        add_test(NAME pk_net_vita_tests COMMAND pk_net_vita_tests)
        add_executable(pk_arena_config_3ds_tests tests/test_arena_config_3ds.c src/platform/3ds/pk_arena_config.c)
        target_include_directories(pk_arena_config_3ds_tests PRIVATE src)
        target_link_libraries(pk_arena_config_3ds_tests PRIVATE SDL3::SDL3)
        set_target_properties(pk_arena_config_3ds_tests PROPERTIES C_STANDARD 99 C_STANDARD_REQUIRED ON C_EXTENSIONS ON)
        add_test(NAME pk_arena_config_3ds_tests COMMAND pk_arena_config_3ds_tests)
        add_executable(pk_identity_3ds_tests tests/test_identity_3ds.c src/net/pk_identity.c)
        target_include_directories(pk_identity_3ds_tests PRIVATE tests/3ds_stub src)
        target_compile_definitions(pk_identity_3ds_tests PRIVATE SDL_PLATFORM_3DS=1)
        pk_set_c99(pk_identity_3ds_tests)
        add_test(NAME pk_identity_3ds_tests COMMAND pk_identity_3ds_tests)
        foreach(_sony_platform PSP VITA)
            string(TOLOWER "${_sony_platform}" _sony_name)
            add_executable(pk_identity_${_sony_name}_tests tests/test_identity_sony.c src/net/pk_identity.c)
            target_include_directories(pk_identity_${_sony_name}_tests PRIVATE tests/sony_stub tests/3ds_stub src)
            target_compile_definitions(pk_identity_${_sony_name}_tests PRIVATE SDL_PLATFORM_${_sony_platform}=1)
            pk_set_c99(pk_identity_${_sony_name}_tests)
            add_test(NAME pk_identity_${_sony_name}_tests COMMAND pk_identity_${_sony_name}_tests)
        endforeach()
        # the platform-independent part of the console cloud save
        find_package(ZLIB)
        if(ZLIB_FOUND)
            add_executable(pk_cloud_tests tests/test_cloud.c src/net/pk_cloud.c)
            target_link_libraries(pk_cloud_tests PRIVATE pkcore ZLIB::ZLIB)
            pk_set_c99(pk_cloud_tests)
            add_test(NAME pk_cloud_tests COMMAND pk_cloud_tests)
        endif()
    endif()
endif()

if (NINTENDO_3DS)
  include(dkp-asset-folder)
  set(PK_ROMFS_DIR "${CMAKE_CURRENT_BINARY_DIR}/romfs")
  file(MAKE_DIRECTORY "${PK_ROMFS_DIR}/assets/fonts")
  set(PK_3DS_FONT_FILES pk_bold12.fnt pk_bold12.png pk_plain12.fnt pk_plain12.png)
  foreach(_font IN LISTS PK_3DS_FONT_FILES)
    configure_file("${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/${_font}"
                   "${PK_ROMFS_DIR}/assets/fonts/${_font}" COPYONLY)
  endforeach()
  dkp_add_asset_target(pk_3ds_romfs "${PK_ROMFS_DIR}")
  dkp_track_assets(pk_3ds_romfs FOLDER assets/fonts FILES ${PK_3DS_FONT_FILES})
  set(SMDH_FILE "${CMAKE_CURRENT_BINARY_DIR}/PhantomKingdom.smdh")
  ctr_generate_smdh("${SMDH_FILE}"
    NAME "PhantomKingdom"
    DESCRIPTION "Pocket Kingdom: Own the World"
    AUTHOR "Michael Fitzmayer"
    ICON "${CMAKE_CURRENT_SOURCE_DIR}/media/icon-3ds.png")
  ctr_create_3dsx(
    PhantomKingdom
    SMDH "${SMDH_FILE}"
    ROMFS pk_3ds_romfs)
endif()
