#include "WindowsPaths.h"

#if WIN
#include <windows.h>
#include <climits>
#include <cwchar>

std::wstring WideFromUTF8(const std::string& str)
{
	if (str.empty() || str.size() > INT_MAX)
		return std::wstring();
	int len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, str.data(), (int)str.size(), NULL, 0);
	if (len <= 0)
		return std::wstring();
	std::wstring wide(len, L'\0');
	if (MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, str.data(), (int)str.size(), &wide[0], len) != len)
		return std::wstring();
	return wide;
}

bool UTF8FromWide(const std::wstring& wide, std::string& utf8)
{
	utf8.clear();
	if (wide.empty())
		return true;
	if (wide.size() > INT_MAX)
		return false;
	int len = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide.data(), (int)wide.size(), NULL, 0, NULL, NULL);
	if (len <= 0)
		return false;
	utf8.assign(len, '\0');
	if (WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, wide.data(), (int)wide.size(), &utf8[0], len, NULL, NULL) !=
		len)
	{
		utf8.clear();
		return false;
	}
	return true;
}

static bool StartsWith(const std::wstring& str, const wchar_t* prefix)
{
	return str.compare(0, wcslen(prefix), prefix) == 0;
}

/// The length of the root of a path with backslashes, which has no long form: 3 for C:\, 2 for C: (a path relative to
/// the current directory of drive C), the length of \\server\share\ for a UNC path (all of it if it is just the share),
/// 1 for \ (the root of the current drive), and 0 for a relative path.
static size_t RootLength(const std::wstring& path)
{
	if (path.size() >= 2 && path[1] == L':' &&
		((path[0] >= L'A' && path[0] <= L'Z') || (path[0] >= L'a' && path[0] <= L'z')))
		return (path.size() >= 3 && path[2] == L'\\') ? 3 : 2;
	if (StartsWith(path, L"\\\\"))
	{
		const size_t server = path.find(L'\\', 2);
		const size_t share = (server == std::wstring::npos) ? server : path.find(L'\\', server + 1);
		return (share == std::wstring::npos) ? path.size() : share + 1;
	}
	return StartsWith(path, L"\\") ? 1 : 0;
}

/// GetLongPathNameW of query, without the prefix (\\?\ or \\?\UNC\) added to the path, if any.
static bool CallGetLongPathName(const std::wstring& query, const std::wstring& prefix, std::wstring& longPath)
{
	DWORD size = GetLongPathNameW(query.c_str(), NULL, 0);
	// The size can change between the calls, if the path is renamed.
	for (int attempt = 0; attempt < 3 && size > 0; attempt++)
	{
		std::wstring buffer(size, L'\0');
		const DWORD written = GetLongPathNameW(query.c_str(), &buffer[0], size);
		if (written == 0)
			return false;
		if (written < size)
		{
			buffer.resize(written);
			if (prefix.empty() || !StartsWith(buffer, prefix.c_str()))
				longPath = buffer;
			else if (prefix.size() > 4) // \\?\UNC\server\share\... is \\server\share\...
				longPath = L"\\\\" + buffer.substr(prefix.size());
			else
				longPath = buffer.substr(prefix.size());
			return !longPath.empty() && !StartsWith(longPath, L"\\\\?\\");
		}
		size = written;
	}
	return false;
}

/// The long form of an existing path with backslashes, from GetLongPathNameW. A path of MAX_PATH (260) characters or
/// more is only found in its \\?\ form (\\?\C:\... or \\?\UNC\server\share\...), and so is one whose long form is
/// that long, so an absolute path is also looked up in that form if it isn't found otherwise. (That form isn't
/// normalized, so it isn't the first choice.)
static bool GetLongPath(const std::wstring& path, std::wstring& longPath)
{
	if (path.size() < MAX_PATH && CallGetLongPathName(path, std::wstring(), longPath))
		return true;
	if (StartsWith(path, L"\\\\"))
		return CallGetLongPathName(L"\\\\?\\UNC\\" + path.substr(2), L"\\\\?\\UNC\\", longPath);
	if (RootLength(path) == 3)
		return CallGetLongPathName(L"\\\\?\\" + path, L"\\\\?\\", longPath);
	return false;
}

std::string LongPathName(const std::string& utf8Path)
{
	if (utf8Path.find('\0') != std::string::npos)
		return utf8Path;
	std::wstring path = WideFromUTF8(utf8Path);
	if (path.empty())
		return utf8Path;
	for (auto& c : path)
		if (c == L'/')
			c = L'\\';
	// \\?\ and \\.\ paths aren't parsed as other paths are.
	if (StartsWith(path, L"\\\\?\\") || StartsWith(path, L"\\\\.\\"))
		return utf8Path;

	const size_t root = RootLength(path);
	// GetLongPathNameW looks up each component as FindFirstFileW does, which takes * ? < > and " as wildcards, so it
	// would replace a pattern (in a path spec such as C:\repo\*.txt) by the first file it matches. So only look at the
	// components before the first one with any of them (or with |, which no file name can have either).
	size_t end = path.find_first_of(L"*?<>\"|", root);
	if (end == std::wstring::npos)
		end = path.size();
	else
	{
		end = path.rfind(L'\\', end);
		if (end == std::wstring::npos || end < root)
			end = root;
	}

	// The deepest part of the path that exists (without the separators after it, which are kept in the rest).
	while (end > root)
	{
		while (end > root && path[end - 1] == L'\\')
			end--;
		if (end <= root)
			break;
		std::wstring longPrefix;
		if (GetLongPath(path.substr(0, end), longPrefix))
		{
			std::string result;
			return UTF8FromWide(longPrefix + path.substr(end), result) ? result : utf8Path;
		}
		// Whatever the reason (the path doesn't exist, or a directory in it can't be read), try its parent.
		const size_t separator = path.rfind(L'\\', end - 1);
		if (separator == std::wstring::npos || separator < root)
			break;
		end = separator;
	}
	return utf8Path;
}

#else

std::string LongPathName(const std::string& utf8Path)
{
	return utf8Path;
}

#endif // WIN
