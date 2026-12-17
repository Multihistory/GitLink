cmake_minimum_required(VERSION 3.16)

# Builds the GitLink LibraryLink library into GitLink/LibraryResources/<SystemID>.
#
# Build the dependencies first with scripts/build-deps.sh, then:
#   cmake -S . -B build/<SystemID> -DCMAKE_BUILD_TYPE=Release
#   cmake --build build/<SystemID>
#
# Options:
#   WOLFRAM_INSTALLATION: the Wolfram installation (or an extracted subset of one, see scripts/get-wolfram-sdk.sh) to
#     take the LibraryLink and MathLink headers from. For example, /Applications/Wolfram.app/Contents. Found
#     automatically in the usual places if not given.
#   GITLINK_SYSTEM_ID: the Wolfram SystemID to build for. Defaults to the one of the target platform.
#   GITLINK_DEPS_DIR: where scripts/build-deps.sh installed the dependencies. Defaults to build/deps/<SystemID>.
#   GITLINK_BUILD_TESTS: also build windowsPathsTest, the test of src/classes/WindowsPaths.cpp, which CI runs on
#     Windows (see tests/WindowsPathsTest.cpp). Off by default.

if(NOT CMAKE_OSX_DEPLOYMENT_TARGET)
  # Must be set before project(). Keep in sync with scripts/build-deps.sh. (10.13 is the oldest deployment target
  # that current Xcode supports.)
  if(CMAKE_OSX_ARCHITECTURES STREQUAL "x86_64")
    set(CMAKE_OSX_DEPLOYMENT_TARGET "10.13" CACHE STRING "Minimum macOS version")
  else()
    set(CMAKE_OSX_DEPLOYMENT_TARGET "11.0" CACHE STRING "Minimum macOS version")
  endif()
endif()

# Link the static C++ runtime on Windows (/MT), as the dependencies do.
cmake_policy(SET CMP0091 NEW)
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

project(GitLink LANGUAGES C CXX)

if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release CACHE STRING "Build type" FORCE)
endif()

# SystemID

if(NOT GITLINK_SYSTEM_ID)
  if(APPLE)
    if(CMAKE_OSX_ARCHITECTURES)
      set(_arch "${CMAKE_OSX_ARCHITECTURES}")
    else()
      set(_arch "${CMAKE_SYSTEM_PROCESSOR}")
    endif()
    if(_arch MATCHES "^(arm64|aarch64)$")
      set(GITLINK_SYSTEM_ID "MacOSX-ARM64")
    elseif(_arch STREQUAL "x86_64")
      set(GITLINK_SYSTEM_ID "MacOSX-x86-64")
    else()
      message(FATAL_ERROR "Set CMAKE_OSX_ARCHITECTURES to either arm64 or x86_64 (not ${_arch}).")
    endif()
  elseif(WIN32)
    set(GITLINK_SYSTEM_ID "Windows-x86-64")
  elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
    set(GITLINK_SYSTEM_ID "Linux-ARM64")
  else()
    set(GITLINK_SYSTEM_ID "Linux-x86-64")
  endif()
endif()
message(STATUS "GitLink SystemID: ${GITLINK_SYSTEM_ID}")

# Wolfram LibraryLink and MathLink

if(NOT WOLFRAM_INSTALLATION)
  file(GLOB _wolframCandidates
    "/Applications/Wolfram.app/Contents"
    "/Applications/Mathematica.app/Contents"
    "/Applications/Wolfram Engine.app/Contents"
    "/Applications/Wolfram Desktop.app/Contents"
    "/usr/local/Wolfram/Wolfram/*"
    "/usr/local/Wolfram/Mathematica/*"
    "/usr/local/Wolfram/WolframEngine/*"
    "/opt/Wolfram/*/*"
    "C:/Program Files/Wolfram Research/Wolfram/*"
    "C:/Program Files/Wolfram Research/Mathematica/*"
    "C:/Program Files/Wolfram Research/Wolfram Engine/*")
  foreach(_candidate IN LISTS _wolframCandidates)
    if(EXISTS "${_candidate}/SystemFiles/IncludeFiles/C/WolframLibrary.h")
      set(WOLFRAM_INSTALLATION "${_candidate}")
    endif()
  endforeach()
endif()
set(WOLFRAM_INSTALLATION "${WOLFRAM_INSTALLATION}" CACHE PATH "Wolfram installation to take the headers from")
set(_libraryLinkIncludeDir "${WOLFRAM_INSTALLATION}/SystemFiles/IncludeFiles/C")
set(_mathLinkDir "${WOLFRAM_INSTALLATION}/SystemFiles/Links/MathLink/DeveloperKit/${GITLINK_SYSTEM_ID}/CompilerAdditions")
if(NOT EXISTS "${_libraryLinkIncludeDir}/WolframLibrary.h" OR NOT EXISTS "${_mathLinkDir}/mathlink.h")
  message(FATAL_ERROR
    "Could not find WolframLibrary.h and mathlink.h for ${GITLINK_SYSTEM_ID} in WOLFRAM_INSTALLATION "
    "(\"${WOLFRAM_INSTALLATION}\"). Set it to a Wolfram installation, such as /Applications/Wolfram.app/Contents.")
endif()
message(STATUS "Wolfram installation: ${WOLFRAM_INSTALLATION}")

# Dependencies (static libraries from scripts/build-deps.sh)

set(GITLINK_DEPS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/build/deps/${GITLINK_SYSTEM_ID}" CACHE PATH
  "Where scripts/build-deps.sh installed the dependencies")
if(NOT EXISTS "${GITLINK_DEPS_DIR}/include/git2.h")
  message(FATAL_ERROR "Could not find the dependencies in ${GITLINK_DEPS_DIR}. Run scripts/build-deps.sh first.")
endif()
message(STATUS "Dependencies: ${GITLINK_DEPS_DIR}")

function(gitlink_find_static_library variable)
  find_library(${variable} NAMES ${ARGN} PATHS "${GITLINK_DEPS_DIR}/lib" NO_DEFAULT_PATH REQUIRED)
endfunction()
gitlink_find_static_library(GITLINK_LIBGIT2 git2)
gitlink_find_static_library(GITLINK_LIBSSH2 ssh2 libssh2_static libssh2)
gitlink_find_static_library(GITLINK_LIBSSL ssl libssl)
gitlink_find_static_library(GITLINK_LIBCRYPTO crypto libcrypto)

# The library

file(GLOB_RECURSE _sources CONFIGURE_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp")
add_library(gitLink SHARED ${_sources})

set_target_properties(gitLink PROPERTIES
  PREFIX ""
  OUTPUT_NAME "gitLink"
  CXX_STANDARD 17
  CXX_STANDARD_REQUIRED ON
  CXX_EXTENSIONS OFF
  CXX_VISIBILITY_PRESET hidden
  VISIBILITY_INLINES_HIDDEN ON)
if(APPLE)
  # As with CreateLibrary.
  set_target_properties(gitLink PROPERTIES INSTALL_NAME_DIR "@rpath")
endif()

set(GITLINK_OUTPUT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/GitLink/LibraryResources/${GITLINK_SYSTEM_ID}" CACHE PATH
  "Where to put the built library")
foreach(_config IN ITEMS "" _DEBUG _RELEASE _RELWITHDEBINFO _MINSIZEREL)
  set_target_properties(gitLink PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY${_config} "${GITLINK_OUTPUT_DIR}"
    RUNTIME_OUTPUT_DIRECTORY${_config} "${GITLINK_OUTPUT_DIR}"
    # Keep the Windows import library out of the paclet.
    ARCHIVE_OUTPUT_DIRECTORY${_config} "${CMAKE_CURRENT_BINARY_DIR}")
endforeach()

target_include_directories(gitLink PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/src/classes"
  "${CMAKE_CURRENT_SOURCE_DIR}/src/interface"
  "${GITLINK_DEPS_DIR}/include")
target_include_directories(gitLink SYSTEM PRIVATE "${_libraryLinkIncludeDir}" "${_mathLinkDir}")

# GIT_DEPRECATE_HARD hides libgit2's deprecated names, so that using one fails the build.
target_compile_definitions(gitLink PRIVATE SIXTYFOURBIT GIT_DEPRECATE_HARD $<$<CONFIG:Debug>:DEBUG=1>)
if(APPLE)
  target_compile_definitions(gitLink PRIVATE MAC)
elseif(WIN32)
  # _CRT_NONSTDC_NO_WARNINGS: POSIX names like strdup are fine
  target_compile_definitions(gitLink PRIVATE WIN _CRT_SECURE_NO_WARNINGS _CRT_NONSTDC_NO_WARNINGS NOMINMAX
    WIN32_LEAN_AND_MEAN)
else()
  target_compile_definitions(gitLink PRIVATE UNIX)
endif()

if(MSVC)
  target_compile_options(gitLink PRIVATE /W3 /EHsc /utf-8 /permissive-)
else()
  target_compile_options(gitLink PRIVATE -Wall -Wno-unused-parameter)
endif()

target_link_libraries(gitLink PRIVATE
  "${GITLINK_LIBGIT2}" "${GITLINK_LIBSSH2}" "${GITLINK_LIBSSL}" "${GITLINK_LIBCRYPTO}")

if(APPLE)
  # The kernel has already loaded the MathLink framework when it loads the library, so link to it by its install
  # name (@rpath/mathlink.framework/...), as CreateLibrary does.
  # Export only the library functions, not the symbols of the static dependencies.
  target_link_options(gitLink PRIVATE "-F${_mathLinkDir}" "-Wl,-dead_strip"
    "-Wl,-exported_symbol,_Git*" "-Wl,-exported_symbol,_ToGitObject" "-Wl,-exported_symbol,_WolframLibrary_*")
  target_link_libraries(gitLink PRIVATE
    "-framework mathlink" "-framework CoreFoundation" "-framework Security" iconv)
elseif(WIN32)
  file(GLOB _mathLinkImportLibrary "${_mathLinkDir}/ml64i4m.lib" "${_mathLinkDir}/ml64i*m.lib")
  list(GET _mathLinkImportLibrary 0 _mathLinkImportLibrary)
  if(NOT _mathLinkImportLibrary)
    message(FATAL_ERROR "Could not find the MathLink import library (ml64i4m.lib) in ${_mathLinkDir}.")
  endif()
  target_link_libraries(gitLink PRIVATE "${_mathLinkImportLibrary}"
    winhttp rpcrt4 crypt32 ole32 advapi32 secur32 ws2_32 bcrypt user32 shlwapi gdi32)
else()
  # As with CreateLibrary, don't link MathLink: its functions are resolved from the kernel when the library is
  # loaded. Export only the library functions, and keep the symbols of the static dependencies (notably OpenSSL)
  # and of the C++ runtime private, so that they don't clash with the libraries the kernel has already loaded.
  set(_versionScript "${CMAKE_CURRENT_BINARY_DIR}/gitLink.map")
  file(WRITE "${_versionScript}" "{\n  global: Git*; ToGitObject; WolframLibrary_*;\n  local: *;\n};\n")
  target_link_options(gitLink PRIVATE
    -static-libstdc++ -static-libgcc "-Wl,--exclude-libs,ALL" "-Wl,--version-script=${_versionScript}"
    "-Wl,--as-needed")
  find_package(Threads REQUIRED)
  target_link_libraries(gitLink PRIVATE Threads::Threads ${CMAKE_DL_LIBS} rt)
endif()

# Tests

option(GITLINK_BUILD_TESTS "Build windowsPathsTest" OFF)
if(GITLINK_BUILD_TESTS)
  add_executable(windowsPathsTest tests/WindowsPathsTest.cpp src/classes/WindowsPaths.cpp)
  set_target_properties(windowsPathsTest PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON CXX_EXTENSIONS OFF)
  target_include_directories(windowsPathsTest PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src/classes")
  if(WIN32)
    target_compile_definitions(windowsPathsTest PRIVATE WIN _CRT_SECURE_NO_WARNINGS NOMINMAX WIN32_LEAN_AND_MEAN)
  endif()
  if(MSVC)
    target_compile_options(windowsPathsTest PRIVATE /W3 /EHsc /utf-8 /permissive-)
  else()
    target_compile_options(windowsPathsTest PRIVATE -Wall)
  endif()
endif()
