#ifndef WindowsPaths_h_
#define WindowsPaths_h_ 1

// Paths on Windows: UTF-8 (as strings cross LibraryLink and libgit2) to and from UTF-16 (as the Windows API takes
// them), and 8.3 short names. This file doesn't depend on LibraryLink, so that tests/WindowsPathsTest.cpp can test it
// by itself.

#include <string>

/// The path with its 8.3 short names (such as RUNNER~1 for runneradmin, or PROGRA~1 for Program Files) replaced by
/// the long names, as libgit2 gives the working directory, on Windows. The deepest part of the path which exists is
/// expanded with GetLongPathNameW, and the rest, which doesn't exist (yet), is kept as it is, as are the components
/// from the first one with wildcards (* ? < > " |) on. Forward slashes become backslashes. (A relative path is looked
/// up from the current directory.) If nothing in the path exists, or anything fails, the path itself is returned, as
/// it is off Windows.
std::string LongPathName(const std::string& utf8Path);

#if WIN
/// The UTF-16 form of a UTF-8 string, or an empty string if it isn't valid UTF-8.
std::wstring WideFromUTF8(const std::string& str);

/// Converts UTF-16 to UTF-8. False if wide isn't valid UTF-16 (e.g. it has an unpaired surrogate, which file names on
/// Windows can have).
bool UTF8FromWide(const std::wstring& wide, std::string& utf8);
#endif // WIN

#endif // WindowsPaths_h_
