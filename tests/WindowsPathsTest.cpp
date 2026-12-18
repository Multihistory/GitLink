// Tests LongPathName (src/classes/WindowsPaths.cpp), with which GitAdd and GitReset expand the 8.3 short names in
// paths on Windows. CMake builds it with -DGITLINK_BUILD_TESTS=ON, and CI runs it on Windows:
//
//   windowsPathsTest [directory ...]
//
// On Windows, it makes directories and files with long and non-ASCII names in the first of the given directories (or
// else %TEMP%, or the current directory) whose volume makes 8.3 names, and checks what LongPathName makes of their short
// names, which GetShortPathNameW gives. It fails if no directory gets 8.3 names, rather than test nothing. Elsewhere,
// it checks that LongPathName gives back the path. Exits with 1 if a check fails.

#include "WindowsPaths.h"

#include <cstdio>
#include <string>
#include <vector>

static int checks = 0;
static int failures = 0;

static void report(bool passed, const std::string& name, const std::string& input, const std::string& actual,
	const std::string& expected)
{
	checks++;
	if (passed)
		return;
	failures++;
	std::printf("FAILED: %s\n  input:    %s\n  actual:   %s\n  expected: %s\n", name.c_str(), input.c_str(),
		actual.c_str(), expected.c_str());
}

#if WIN

#include <windows.h>
#include <cwctype>

static std::string UTF8(const std::wstring& wide)
{
	std::string utf8;
	return UTF8FromWide(wide, utf8) ? utf8 : std::string("<not valid UTF-16>");
}

static bool EqualIgnoringCase(const std::wstring& a, const std::wstring& b)
{
	if (a.size() != b.size())
		return false;
	for (size_t i = 0; i < a.size(); i++)
		if (std::towupper(a[i]) != std::towupper(b[i]))
			return false;
	return true;
}

static bool EndsWith(const std::wstring& str, const std::wstring& suffix)
{
	return str.size() >= suffix.size() && str.compare(str.size() - suffix.size(), suffix.size(), suffix) == 0;
}

static std::wstring Slashes(std::wstring path)
{
	for (auto& c : path)
		if (c == L'\\')
			c = L'/';
	return path;
}

/// The \\?\ form of an absolute path, which the file functions take at any length.
static std::wstring Extended(const std::wstring& path)
{
	if (path.compare(0, 2, L"\\\\") == 0)
		return L"\\\\?\\UNC\\" + path.substr(2);
	return L"\\\\?\\" + path;
}

static std::wstring WithoutExtendedPrefix(const std::wstring& path)
{
	if (path.compare(0, 8, L"\\\\?\\UNC\\") == 0)
		return L"\\\\" + path.substr(8);
	if (path.compare(0, 4, L"\\\\?\\") == 0)
		return path.substr(4);
	return path;
}

/// GetShortPathNameW or GetLongPathNameW of an existing path, or an empty string if it fails.
static std::wstring ConvertPath(DWORD (WINAPI *convert)(LPCWSTR, LPWSTR, DWORD), const std::wstring& path)
{
	const std::wstring query = Extended(path);
	DWORD size = convert(query.c_str(), NULL, 0);
	if (size == 0)
		return std::wstring();
	std::wstring buffer(size, L'\0');
	DWORD written = convert(query.c_str(), &buffer[0], size);
	if (written == 0 || written >= size)
		return std::wstring();
	buffer.resize(written);
	return WithoutExtendedPrefix(buffer);
}

static std::wstring ShortPath(const std::wstring& path) { return ConvertPath(GetShortPathNameW, path); }
static std::wstring LongPath(const std::wstring& path) { return ConvertPath(GetLongPathNameW, path); }

static bool MakeDirectory(const std::wstring& path)
{
	return CreateDirectoryW(Extended(path).c_str(), NULL) != 0;
}

static bool MakeFile(const std::wstring& path)
{
	HANDLE file = CreateFileW(Extended(path).c_str(), GENERIC_WRITE, 0, NULL, CREATE_NEW, FILE_ATTRIBUTE_NORMAL, NULL);
	if (file == INVALID_HANDLE_VALUE)
		return false;
	CloseHandle(file);
	return true;
}

static void RemoveTree(const std::wstring& path)
{
	WIN32_FIND_DATAW data;
	HANDLE find = FindFirstFileW((Extended(path) + L"\\*").c_str(), &data);
	if (find != INVALID_HANDLE_VALUE)
	{
		do
		{
			const std::wstring name = data.cFileName;
			if (name == L"." || name == L"..")
				continue;
			const std::wstring child = path + L"\\" + name;
			if ((data.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != 0)
				RemoveTree(child);
			else
				DeleteFileW(Extended(child).c_str());
		} while (FindNextFileW(find, &data));
		FindClose(find);
	}
	RemoveDirectoryW(Extended(path).c_str());
}

static std::wstring LastComponent(const std::wstring& path)
{
	const size_t separator = path.rfind(L'\\');
	return separator == std::wstring::npos ? path : path.substr(separator + 1);
}

/// Whether the last component of path has an 8.3 short name other than itself.
static bool HasShortName(const std::wstring& path)
{
	const std::wstring shortPath = ShortPath(path);
	return !shortPath.empty() && !EqualIgnoringCase(LastComponent(shortPath), LastComponent(path));
}

/// Checks that LongPathName gives expected for input. The result must be the same as expected but for case in the
/// part that the test didn't make (that of the directory the test is in, such as C:\Users\runneradmin), and exactly the
/// same in the rest, which has the names the test gave the directories and files it made.
static void checkLong(const std::string& name, const std::wstring& input, const std::wstring& expected,
	const std::wstring& exactSuffix)
{
	const std::string actual = LongPathName(UTF8(input));
	const std::wstring wideActual = WideFromUTF8(actual);
	report(EqualIgnoringCase(wideActual, expected) && EndsWith(wideActual, exactSuffix), name, UTF8(input), actual,
		UTF8(expected));
}

/// Checks that LongPathName gives back the input (as UTF-8 bytes) unchanged.
static void checkUnchanged(const std::string& name, const std::string& input)
{
	const std::string actual = LongPathName(input);
	report(actual == input, name, input, actual, input);
}

static std::vector<std::wstring> CandidateDirectories(int argc, wchar_t** argv)
{
	std::vector<std::wstring> candidates;
	for (int i = 1; i < argc; i++)
		candidates.push_back(argv[i]);
	wchar_t buffer[MAX_PATH + 1];
	DWORD length = GetTempPathW(MAX_PATH + 1, buffer);
	if (length > 0 && length <= MAX_PATH)
		candidates.push_back(std::wstring(buffer, length));
	length = GetCurrentDirectoryW(MAX_PATH + 1, buffer);
	if (length > 0 && length <= MAX_PATH)
		candidates.push_back(std::wstring(buffer, length));
	return candidates;
}

int wmain(int argc, wchar_t** argv)
{
	// A directory on a volume that makes 8.3 names, in long form, and the test's own directory in it.
	std::wstring base, root;
	for (auto candidate : CandidateDirectories(argc, argv))
	{
		while (candidate.size() > 3 && candidate.back() == L'\\')
			candidate.pop_back();
		std::wstring longCandidate = LongPath(candidate);
		while (!longCandidate.empty() && longCandidate.back() == L'\\')
			longCandidate.pop_back();
		if (longCandidate.empty())
		{
			std::printf("Can't use %s: it doesn't exist.\n", UTF8(candidate).c_str());
			continue;
		}
		const std::wstring directory =
			longCandidate + L"\\GitLink LongPathName test " + std::to_wstring(GetCurrentProcessId());
		if (!MakeDirectory(directory))
		{
			std::printf("Can't use %s: can't make a directory there (error %lu).\n", UTF8(longCandidate).c_str(),
				(unsigned long)GetLastError());
			continue;
		}
		if (HasShortName(directory))
		{
			base = longCandidate;
			root = directory;
			break;
		}
		std::printf("Can't use %s: its volume doesn't make 8.3 names.\n", UTF8(longCandidate).c_str());
		RemoveTree(directory);
	}
	if (root.empty())
	{
		std::printf("FAILED: none of the directories is on a volume that makes 8.3 names, so nothing was tested.\n");
		return 1;
	}
	std::printf("Testing in %s (%s)\n", UTF8(root).c_str(), UTF8(ShortPath(root)).c_str());

	// The directories and files to look up by their short names, and their names relative to root, which are compared
	// exactly. The last two characters of the emoji directory's name are a surrogate pair.
	std::wstring unpaired = L"Unpaired ";
	unpaired += (wchar_t)0xD800;
	unpaired += L" Surrogate Directory";
	struct Item { std::wstring relative; bool directory; };
	std::vector<Item> items = {
		{L"Long Directory Name", true},
		{L"Long Directory Name\\Long File Name.txt", false},
		{L"\u00DCn\u00EFc\u00F6d\u00E9 D\u00EFr\u00EBct\u00F6ry", true},
		{L"\u00DCn\u00EFc\u00F6d\u00E9 D\u00EFr\u00EBct\u00F6ry\\\u65E5\u672C\u8A9E\u306E\u30D5\u30A1\u30A4\u30EB.txt", false},
		{L"Emoji Directory \U0001F600", true},
		{unpaired, true},
	};
	// Directories nested until the path is well over MAX_PATH (260) characters, with a file at the bottom.
	std::wstring deep;
	for (int level = 1; (root + L"\\" + deep).size() < 320; level++)
	{
		deep += (deep.empty() ? L"" : L"\\") + std::wstring(L"Nested Directory Name ") + std::to_wstring(level);
		items.push_back({deep, true});
	}
	const std::wstring deepFile = deep + L"\\Long File Name.txt";
	items.push_back({deepFile, false});

	for (const auto& item : items)
	{
		const std::wstring path = root + L"\\" + item.relative;
		if (!(item.directory ? MakeDirectory(path) : MakeFile(path)))
		{
			std::printf("FAILED: can't make %s (error %lu).\n", UTF8(path).c_str(), (unsigned long)GetLastError());
			RemoveTree(root);
			return 1;
		}
	}

	auto shortOf = [&](const std::wstring& relative) {
		const std::wstring path = root + L"\\" + relative;
		const std::wstring shortPath = ShortPath(path);
		if (shortPath.empty() || !HasShortName(path))
		{
			std::printf("FAILED: %s has no 8.3 short name.\n", UTF8(path).c_str());
			failures++;
		}
		return shortPath;
	};
	auto longOf = [&](const std::wstring& relative) { return root + L"\\" + relative; };
	const std::wstring rootName = root.substr(base.size());

	// Each of the directories and files, by its short name.
	for (const auto& item : items)
	{
		if (item.relative == unpaired)
			continue;
		checkLong("short path of " + UTF8(item.relative), shortOf(item.relative), longOf(item.relative),
			rootName + L"\\" + item.relative);
	}

	const std::wstring directory = L"Long Directory Name";
	const std::wstring file = L"Long Directory Name\\Long File Name.txt";
	const std::wstring shortDirectory = shortOf(directory);
	const std::wstring shortFile = shortOf(file);

	// Paths that don't exist (yet): the part that exists is expanded, and the rest is kept as it is.
	checkLong("nonexistent file", shortDirectory + L"\\NEWFIL~1.TXT", longOf(directory) + L"\\NEWFIL~1.TXT",
		directory + L"\\NEWFIL~1.TXT");
	checkLong("nonexistent directories", shortDirectory + L"\\New Directory\\NEWDIR~1\\file.txt",
		longOf(directory) + L"\\New Directory\\NEWDIR~1\\file.txt", directory + L"\\New Directory\\NEWDIR~1\\file.txt");
	checkLong("below a file", shortFile + L"\\more", longOf(file) + L"\\more", file + L"\\more");

	// Separators.
	checkLong("forward slashes", Slashes(shortFile), longOf(file), file);
	checkLong("trailing separator", shortDirectory + L"\\", longOf(directory) + L"\\", directory + L"\\");
	checkLong("trailing forward slash", Slashes(shortDirectory) + L"/", longOf(directory) + L"\\", directory + L"\\");

	// Drive letter case.
	if (shortFile.size() > 2 && shortFile[1] == L':')
	{
		std::wstring lowerDrive = shortFile, upperDrive = shortFile;
		lowerDrive[0] = (wchar_t)std::towlower(lowerDrive[0]);
		upperDrive[0] = (wchar_t)std::towupper(upperDrive[0]);
		checkLong("lowercase drive letter", lowerDrive, longOf(file), file);
		checkLong("uppercase drive letter", upperDrive, longOf(file), file);
	}

	// Wildcards, which GetLongPathNameW mustn't see: the file matches *.txt and ????????.txt.
	checkLong("* in the last component", shortDirectory + L"\\*.txt", longOf(directory) + L"\\*.txt",
		directory + L"\\*.txt");
	checkLong("? in the last component", shortDirectory + L"\\Long File Name.tx?",
		longOf(directory) + L"\\Long File Name.tx?", directory + L"\\Long File Name.tx?");
	const std::wstring shortRoot = ShortPath(root);
	checkLong("* in a directory", shortRoot + L"\\Long*\\LONGFI~1.TXT", root + L"\\Long*\\LONGFI~1.TXT",
		rootName + L"\\Long*\\LONGFI~1.TXT");

	// Paths of MAX_PATH (260) characters or more. The short form of the deepest file is shorter than that; with a short
	// name only in its last component, it's longer, and is looked up in its \\?\ form.
	const std::wstring deepShort = shortOf(deepFile);
	const std::wstring deepMixed = longOf(deep) + deepShort.substr(deepShort.rfind(L'\\'));
	if (longOf(deepFile).size() < MAX_PATH || deepMixed.size() < MAX_PATH)
	{
		std::printf("FAILED: the deep paths are shorter than MAX_PATH.\n");
		failures++;
	}
	checkLong("long path, shorter in short form", deepShort, longOf(deepFile), deepFile);
	checkLong("long path with a short last component", deepMixed, longOf(deepFile), deepFile);
	checkLong("long path, not existing", Slashes(deepMixed) + L"/new/NEWFIL~1.TXT",
		longOf(deepFile) + L"\\new\\NEWFIL~1.TXT", deepFile + L"\\new\\NEWFIL~1.TXT");

	// A relative path is looked up from the current directory. GetLongPathNameW may make it absolute.
	wchar_t savedDirectory[MAX_PATH + 1];
	DWORD savedLength = GetCurrentDirectoryW(MAX_PATH + 1, savedDirectory);
	if (SetCurrentDirectoryW(root.c_str()))
	{
		const std::wstring relativeShort = shortFile.substr(shortRoot.size() + 1);
		const std::string actual = LongPathName(UTF8(relativeShort));
		const std::wstring wideActual = WideFromUTF8(actual);
		report(wideActual == file || (EqualIgnoringCase(wideActual, longOf(file)) && EndsWith(wideActual, file)),
			"relative path", UTF8(relativeShort), actual, UTF8(file) + " or " + UTF8(longOf(file)));
		checkUnchanged("relative path that doesn't exist", "No Such Directory/NOSUCH~1.TXT");
	}
	else
	{
		std::printf("FAILED: can't change to %s.\n", UTF8(root).c_str());
		failures++;
	}
	if (savedLength > 0 && savedLength <= MAX_PATH)
		SetCurrentDirectoryW(savedDirectory);

	// UNC paths, through the administrative share of the drive (\\localhost\C$\...), if there is one.
	if (base.size() > 2 && base[1] == L':')
	{
		const std::wstring share = std::wstring(L"\\\\localhost\\") + base[0] + L"$";
		const std::wstring uncShortFile = share + shortFile.substr(2);
		if (LongPath(uncShortFile).empty())
			std::printf("Skipped the UNC paths: %s can't be read here.\n", UTF8(uncShortFile).c_str());
		else
		{
			checkLong("UNC path", uncShortFile, share + longOf(file).substr(2), file);
			checkLong("UNC path with forward slashes", Slashes(uncShortFile), share + longOf(file).substr(2), file);
			checkLong("UNC path, not existing", uncShortFile + L"\\new", share + longOf(file).substr(2) + L"\\new",
				file + L"\\new");
			const std::wstring uncDeepMixed = share + deepMixed.substr(2);
			checkLong("long UNC path", uncDeepMixed, share + longOf(deepFile).substr(2), deepFile);
			checkUnchanged("UNC share only", UTF8(share));
		}
	}

	// Whenever something fails, the path is given back as it is.
	const std::wstring shortUnpaired = shortOf(unpaired);
	checkUnchanged("long name that isn't valid UTF-16", UTF8(shortUnpaired + L"\\file.txt"));
	checkUnchanged("nothing exists", "Q:/No Such Directory/NOSUCH~1/file.txt");
	checkUnchanged("not valid UTF-8", UTF8(shortDirectory) + "\\\xff\xfe.txt");
	checkUnchanged("null character", UTF8(shortDirectory) + std::string("\0x", 2));
	checkUnchanged("empty", "");
	checkUnchanged("drive root", "C:\\");
	checkUnchanged("\\\\?\\ path", UTF8(Extended(shortFile)));
	checkUnchanged("wildcard in the first component", UTF8(shortRoot.substr(0, 3)) + "*\\LONGFI~1.TXT");

	RemoveTree(root);
	std::printf("%d checks, %d failed.\n", checks, failures);
	return failures == 0 ? 0 : 1;
}

#else

int main()
{
	// Off Windows, there are no short names, and LongPathName gives back the path.
	const std::vector<std::string> paths = {"", "/", "/tmp/LONGDI~1/LONGFI~1.TXT", "relative/LONGDI~1",
		"C:\\PROGRA~1\\file.txt", "\\\\server\\share\\LONGDI~1", "/tmp/*.txt", std::string("/tmp/\xff\0x", 8)};
	for (const auto& path : paths)
	{
		const std::string actual = LongPathName(path);
		report(actual == path, "unchanged", path, actual, path);
	}
	std::printf("%d checks, %d failed.\n", checks, failures);
	return failures == 0 ? 0 : 1;
}

#endif // WIN
