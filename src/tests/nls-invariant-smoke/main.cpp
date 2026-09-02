#include "platform/nls_invariant.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

using namespace leanclr;
using leanclr::platform::nls::win32::kCstrEqual;
using leanclr::platform::nls::win32::kCstrGreaterThan;
using leanclr::platform::nls::win32::kCstrLessThan;
using leanclr::platform::nls::win32::kErrorInsufficientBuffer;
using leanclr::platform::nls::win32::kErrorInvalidFlags;
using leanclr::platform::nls::win32::kErrorInvalidParameter;
using leanclr::platform::nls::win32::kFindEndsWith;
using leanclr::platform::nls::win32::kFindFromEnd;
using leanclr::platform::nls::win32::kFindFromStart;
using leanclr::platform::nls::win32::kFindStartsWith;
using leanclr::platform::nls::win32::kLcMapLowerCase;
using leanclr::platform::nls::win32::kLcMapSortKey;
using leanclr::platform::nls::win32::kLcMapTitleCase;
using leanclr::platform::nls::win32::kLcMapUpperCase;
using leanclr::platform::nls::win32::kNormIgnoreCase;

namespace
{

int g_failures = 0;
int g_checks = 0;

void check(bool condition, const std::string& what)
{
    ++g_checks;
    if (!condition)
    {
        ++g_failures;
        std::printf("FAIL: %s\n", what.c_str());
    }
}

void check_eq(int32_t actual, int32_t expected, const std::string& what)
{
    ++g_checks;
    if (actual != expected)
    {
        ++g_failures;
        std::printf("FAIL: %s -> got %d, expected %d\n", what.c_str(), actual, expected);
    }
}

std::vector<Utf16Char> u16(const char* ascii)
{
    std::vector<Utf16Char> out;
    for (const char* p = ascii; *p != '\0'; ++p)
    {
        out.push_back(static_cast<Utf16Char>(static_cast<unsigned char>(*p)));
    }
    out.push_back(0);
    return out;
}

struct FindCase
{
    const char* source;
    const char* value;
    uint32_t flags;
    bool pass_lengths;
    const char* label;
};

const FindCase kFindCases[] = {
    {"__BoolValue", "__", kFindStartsWith, true, "startswith/hit (the P2 bug)"},
    {"BoolValue", "__", kFindStartsWith, true, "startswith/miss"},
    {"__BoolValue", "", kFindStartsWith, true, "startswith/empty value"},
    {"ab", "abcd", kFindStartsWith, true, "startswith/value longer than source"},
    {"__X_Attrs", "_Attrs", kFindEndsWith, true, "endswith/hit (the P2 bug)"},
    {"__X_Attr", "_Attrs", kFindEndsWith, true, "endswith/miss"},
    {"abc", "", kFindEndsWith, true, "endswith/empty value"},
    {"ab", "abcd", kFindEndsWith, true, "endswith/value longer than source"},
    {"abcabc", "bc", kFindFromStart, true, "fromstart/first occurrence"},
    {"abcabc", "bc", kFindFromEnd, true, "fromend/last occurrence"},
    {"abcabc", "zz", kFindFromStart, true, "fromstart/miss"},
    {"abcabc", "zz", kFindFromEnd, true, "fromend/miss"},
    {"abcabc", "b", 0, true, "no find flag defaults to fromstart"},
    {"ABCabc", "abc", kFindFromStart | kNormIgnoreCase, true, "fromstart/ignorecase"},
    {"__BoolValue", "__", kFindStartsWith, false, "startswith/negative lengths"},
    {"abcabc", "bc", kFindFromEnd, false, "fromend/negative lengths"},
};

void test_find_nls_string()
{
    for (const FindCase& c : kFindCases)
    {
        const std::vector<Utf16Char> source = u16(c.source);
        const std::vector<Utf16Char> value = u16(c.value);
        const int32_t source_length = c.pass_lengths ? static_cast<int32_t>(source.size() - 1) : -1;
        const int32_t value_length = c.pass_lengths ? static_cast<int32_t>(value.size() - 1) : -1;

        int32_t found_length = -999;
        int32_t error = 0;
        const int32_t actual = platform::nls::win32::find_nls_string(c.flags, source.data(), source_length, value.data(), value_length, &found_length, &error);

        const std::string label = std::string("find_nls_string: ") + c.label;

#ifdef _WIN32
        int32_t oracle_found_length = -999;
        const int oracle = ::FindNLSStringEx(LOCALE_NAME_INVARIANT, static_cast<DWORD>(c.flags), reinterpret_cast<LPCWCH>(source.data()), source_length,
                                             reinterpret_cast<LPCWCH>(value.data()), value_length, &oracle_found_length, nullptr, nullptr, 0);
        check_eq(actual, oracle, label + " [vs Win32]");
        if (oracle >= 0)
        {
            check_eq(found_length, oracle_found_length, label + " [found_length vs Win32]");
        }
#else
        if (std::strlen(c.value) == 0)
        {
            check(actual >= 0, label + " [empty value must match]");
        }
        else if (std::strlen(c.value) > std::strlen(c.source))
        {
            check_eq(actual, -1, label + " [longer value must miss]");
        }
        if (actual >= 0 && (c.flags & (kFindStartsWith | kFindEndsWith)) == 0)
        {
            check_eq(found_length, static_cast<int32_t>(std::strlen(c.value)), label + " [found_length]");
        }
#endif
        check_eq(error, 0, label + " [no error on a valid call]");
    }

    const std::vector<Utf16Char> field = u16("__BoolValue");
    const std::vector<Utf16Char> dunder = u16("__");
    check_eq(platform::nls::win32::find_nls_string(kFindStartsWith, field.data(), 11, dunder.data(), 2, nullptr, nullptr), 0,
             "find_nls_string: \"__BoolValue\".StartsWith(\"__\") is a hit at 0");

    const std::vector<Utf16Char> attrs = u16("__X_Attrs");
    const std::vector<Utf16Char> suffix = u16("_Attrs");
    check_eq(platform::nls::win32::find_nls_string(kFindEndsWith, attrs.data(), 9, suffix.data(), 6, nullptr, nullptr), 3,
             "find_nls_string: \"__X_Attrs\".EndsWith(\"_Attrs\") is a hit at 3");

    int32_t error = 0;
    check_eq(platform::nls::win32::find_nls_string(kFindStartsWith, nullptr, 0, dunder.data(), 2, nullptr, &error), -1,
             "find_nls_string: null source returns -1");
    check_eq(error, kErrorInvalidParameter, "find_nls_string: null source sets ERROR_INVALID_PARAMETER");

    const std::vector<Utf16Char> haystack = u16("abcabc");
    const std::vector<Utf16Char> needle = u16("bc");
    error = 0;
    check_eq(platform::nls::win32::find_nls_string(kFindFromStart | kFindFromEnd, haystack.data(), 6, needle.data(), 2, nullptr, &error), -1,
             "find_nls_string: fromstart|fromend is an invalid flag combination");
    check_eq(error, kErrorInvalidFlags, "find_nls_string: fromstart|fromend sets ERROR_INVALID_FLAGS");
}

void test_find_string_ordinal()
{
    for (const FindCase& c : kFindCases)
    {
        const std::vector<Utf16Char> source = u16(c.source);
        const std::vector<Utf16Char> value = u16(c.value);
        const int32_t source_length = c.pass_lengths ? static_cast<int32_t>(source.size() - 1) : -1;
        const int32_t value_length = c.pass_lengths ? static_cast<int32_t>(value.size() - 1) : -1;
        const bool ignore_case = (c.flags & kNormIgnoreCase) != 0;
        const uint32_t find_flags = c.flags & ~kNormIgnoreCase;

        const int32_t actual =
            platform::nls::win32::find_string_ordinal(find_flags, source.data(), source_length, value.data(), value_length, ignore_case, nullptr);
        const std::string label = std::string("find_string_ordinal: ") + c.label;

#ifdef _WIN32
        const int oracle = ::FindStringOrdinal(static_cast<DWORD>(find_flags), reinterpret_cast<LPCWCH>(source.data()), source_length,
                                               reinterpret_cast<LPCWCH>(value.data()), value_length, ignore_case ? TRUE : FALSE);
        check_eq(actual, oracle, label + " [vs Win32]");
#else
        if (std::strlen(c.value) > std::strlen(c.source))
        {
            check_eq(actual, -1, label + " [longer value must miss]");
        }
#endif
    }

    const std::vector<Utf16Char> dunder = u16("__");
    int32_t error = 0;
    check_eq(platform::nls::win32::find_string_ordinal(kFindStartsWith, nullptr, 0, dunder.data(), 2, false, &error), -1,
             "find_string_ordinal: null source returns -1");
    check_eq(error, kErrorInvalidParameter, "find_string_ordinal: null source sets ERROR_INVALID_PARAMETER");

    const std::vector<Utf16Char> field = u16("__BoolValue");
    error = 0;
    check_eq(platform::nls::win32::find_string_ordinal(kFindStartsWith, field.data(), 11, nullptr, 0, false, &error), -1,
             "find_string_ordinal: null value returns -1");
    check_eq(error, kErrorInvalidParameter, "find_string_ordinal: null value sets ERROR_INVALID_PARAMETER");
}

struct CompareCase
{
    const char* a;
    const char* b;
    uint32_t flags;
    bool ordinal_diverges;
    const char* label;
};

const CompareCase kCompareCases[] = {
    {"a", "b", 0, false, "a < b"},
    {"b", "a", 0, false, "b > a"},
    {"a", "a", 0, false, "a == a"},
    {"ab", "abc", 0, false, "prefix sorts first"},
    {"abc", "ab", 0, false, "longer sorts last"},
    {"", "", 0, false, "both empty"},
    {"", "a", 0, false, "empty < non-empty"},
    {"ABC", "abc", kNormIgnoreCase, false, "ignorecase equal"},
    {"ABC", "abc", 0, true, "case sensitive differs (ordinal vs linguistic)"},
};

void test_compare_string()
{
    for (const CompareCase& c : kCompareCases)
    {
        const std::vector<Utf16Char> a = u16(c.a);
        const std::vector<Utf16Char> b = u16(c.b);
        const int32_t a_length = static_cast<int32_t>(a.size() - 1);
        const int32_t b_length = static_cast<int32_t>(b.size() - 1);

        int32_t error = 0;
        const int32_t actual = platform::nls::win32::compare_string(c.flags, a.data(), a_length, b.data(), b_length, &error);
        const std::string label = std::string("compare_string: ") + c.label;

        check(actual == kCstrLessThan || actual == kCstrEqual || actual == kCstrGreaterThan, label + " [must be 1/2/3, never 0]");
        check_eq(error, 0, label + " [no error on a valid call]");

        const int32_t reversed = platform::nls::win32::compare_string(c.flags, b.data(), b_length, a.data(), a_length, nullptr);
        check_eq(reversed, kCstrEqual * 2 - actual, label + " [antisymmetric]");

#ifdef _WIN32
        const int oracle = ::CompareStringEx(LOCALE_NAME_INVARIANT, static_cast<DWORD>(c.flags), reinterpret_cast<LPCWCH>(a.data()), a_length,
                                             reinterpret_cast<LPCWCH>(b.data()), b_length, nullptr, nullptr, 0);
        if (c.ordinal_diverges)
        {
            check(actual != oracle, label + " [expected to diverge from Win32; update the note if it stopped]");
        }
        else
        {
            check_eq(actual, oracle, label + " [vs Win32]");
        }
#endif
    }

    const std::vector<Utf16Char> upper = u16("ABC");
    const std::vector<Utf16Char> lower = u16("abc");
    check_eq(platform::nls::win32::compare_string(0, upper.data(), 3, lower.data(), 3, nullptr), kCstrLessThan, "compare_string: \"ABC\" < \"abc\" ordinally");

    int32_t error = 0;
    check_eq(platform::nls::win32::compare_string(0, nullptr, 0, lower.data(), 3, &error), 0, "compare_string: null returns the 0 failure code");
    check_eq(error, kErrorInvalidParameter, "compare_string: null sets ERROR_INVALID_PARAMETER");
}

void test_lc_map_string()
{
    const std::vector<Utf16Char> source = u16("Hello World");
    const int32_t source_length = 11;

    check_eq(platform::nls::win32::lc_map_string(kLcMapUpperCase, source.data(), source_length, nullptr, 0, nullptr), source_length,
             "lc_map_string: zero destination_length returns required chars");

    Utf16Char buffer[32];
    check_eq(platform::nls::win32::lc_map_string(kLcMapUpperCase, source.data(), source_length, buffer, 32, nullptr), source_length,
             "lc_map_string: uppercase returns chars written");
    check(std::memcmp(buffer, u16("HELLO WORLD").data(), 11 * sizeof(Utf16Char)) == 0, "lc_map_string: uppercase content");

    check_eq(platform::nls::win32::lc_map_string(kLcMapLowerCase, source.data(), source_length, buffer, 32, nullptr), source_length,
             "lc_map_string: lowercase returns chars written");
    check(std::memcmp(buffer, u16("hello world").data(), 11 * sizeof(Utf16Char)) == 0, "lc_map_string: lowercase content");

#ifdef _WIN32
    Utf16Char oracle_buffer[32];
    const int oracle = ::LCMapStringEx(LOCALE_NAME_INVARIANT, kLcMapUpperCase, reinterpret_cast<LPCWSTR>(source.data()), source_length,
                                       reinterpret_cast<LPWSTR>(oracle_buffer), 32, nullptr, nullptr, 0);
    check_eq(oracle, source_length, "lc_map_string: Win32 oracle uppercase length");
    const int32_t ours = platform::nls::win32::lc_map_string(kLcMapUpperCase, source.data(), source_length, buffer, 32, nullptr);
    check_eq(ours, oracle, "lc_map_string: uppercase length vs Win32");
    check(std::memcmp(buffer, oracle_buffer, static_cast<size_t>(oracle) * sizeof(Utf16Char)) == 0, "lc_map_string: uppercase content vs Win32 (ASCII)");
#endif

    const std::vector<Utf16Char> a = u16("abc");
    const std::vector<Utf16Char> b = u16("abd");
    uint8_t key_a[16];
    uint8_t key_b[16];
    const int32_t key_a_length = platform::nls::win32::lc_map_string(kLcMapSortKey, a.data(), 3, key_a, 16, nullptr);
    const int32_t key_b_length = platform::nls::win32::lc_map_string(kLcMapSortKey, b.data(), 3, key_b, 16, nullptr);
    check_eq(key_a_length, 6, "lc_map_string: sortkey returns byte count");
    check_eq(key_b_length, 6, "lc_map_string: sortkey returns byte count for b");
    check(std::memcmp(key_a, key_b, 6) < 0, "lc_map_string: sortkey memcmp order matches compare order");

    uint8_t key_upper[16];
    const std::vector<Utf16Char> upper = u16("ABC");
    platform::nls::win32::lc_map_string(kLcMapSortKey | kNormIgnoreCase, upper.data(), 3, key_upper, 16, nullptr);
    platform::nls::win32::lc_map_string(kLcMapSortKey | kNormIgnoreCase, a.data(), 3, key_a, 16, nullptr);
    check(std::memcmp(key_upper, key_a, 6) == 0, "lc_map_string: ignorecase sortkeys of \"ABC\"/\"abc\" are equal");

    int32_t error = 0;
    check_eq(platform::nls::win32::lc_map_string(kLcMapUpperCase, source.data(), source_length, buffer, 3, &error), 0,
             "lc_map_string: insufficient buffer returns 0");
    check_eq(error, kErrorInsufficientBuffer, "lc_map_string: insufficient buffer sets ERROR_INSUFFICIENT_BUFFER");

    const std::vector<Utf16Char> mixed = u16("hELLO wORLD");
    check_eq(platform::nls::win32::lc_map_string(kLcMapTitleCase, mixed.data(), 11, buffer, 32, nullptr), 11, "lc_map_string: titlecase returns chars written");
    check(std::memcmp(buffer, u16("Hello World").data(), 11 * sizeof(Utf16Char)) == 0, "lc_map_string: titlecase content");

    check_eq(platform::nls::win32::lc_map_string(kLcMapSortKey, a.data(), 3, nullptr, 0, nullptr), 6,
             "lc_map_string: zero destination_length returns sortkey bytes");

    error = 0;
    check_eq(platform::nls::win32::lc_map_string(kLcMapSortKey, a.data(), 3, key_a, 3, &error), 0, "lc_map_string: insufficient sortkey buffer returns 0");
    check_eq(error, kErrorInsufficientBuffer, "lc_map_string: insufficient sortkey buffer sets ERROR_INSUFFICIENT_BUFFER");
}

void test_primitives()
{
    const std::vector<Utf16Char> s = u16("__BoolValue");
    check_eq(platform::nls::win32::resolve_length(s.data(), -1), 11, "resolve_length null terminated");
    check_eq(platform::nls::win32::resolve_length(s.data(), 4), 4, "resolve_length explicit");
    check(platform::nls::starts_with(s.data(), 11, u16("__").data(), 2, false), "starts_with hit");
    check(!platform::nls::starts_with(s.data(), 11, u16("_X").data(), 2, false), "starts_with miss");
    check(platform::nls::ends_with(s.data(), 11, u16("Value").data(), 5, false), "ends_with hit");
    check(!platform::nls::ends_with(s.data(), 11, u16("value").data(), 5, false), "ends_with case sensitive");
    check(platform::nls::ends_with(s.data(), 11, u16("value").data(), 5, true), "ends_with ignorecase");
    check_eq(platform::nls::index_of(s.data(), 11, u16("Value").data(), 5, false, true), 6, "index_of forward");
    check_eq(platform::nls::index_of(u16("aXbXc").data(), 5, u16("X").data(), 1, false, false), 3, "index_of backward");
    check_eq(platform::nls::compare_ordinal(u16("a").data(), 1, u16("b").data(), 1, false), -1, "compare_ordinal less");
}

} // namespace

int main()
{
#ifdef _WIN32
    std::printf("nls-invariant-smoke: differential mode (comparing against real Win32 NLS)\n");
#else
    std::printf("nls-invariant-smoke: property mode (no Win32 oracle on this host)\n");
#endif

    test_primitives();
    test_find_nls_string();
    test_find_string_ordinal();
    test_compare_string();
    test_lc_map_string();

    std::printf("nls-invariant-smoke: %d checks, %d failures\n", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
