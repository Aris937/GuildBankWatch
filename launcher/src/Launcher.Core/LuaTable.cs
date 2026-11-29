using System.Globalization;
using System.Text;

namespace GuildBankWatch.Launcher.Core;

/// <summary>
/// Reads the Lua tables the game writes in a SavedVariables file ("Name = { ["key"] = value, ... }"):
/// tables, strings, numbers, booleans and nil, with the "-- [n]" comments the game adds. Nothing is run;
/// anything else is refused.
/// </summary>
public static class LuaTable
{
    /// <summary>The top-level assignments of the file, by name.</summary>
    public static Dictionary<string, object?> ReadFile(string text) => new Reader(text).File();

    /// <summary>The value at a key of a table read here, or null.</summary>
    public static object? Get(object? table, object key) =>
        table is Dictionary<object, object?> t && t.TryGetValue(key is int i ? (double)i : key, out var v) ? v : null;

    private sealed class Reader
    {
        private readonly string _s;
        private int _i;

        public Reader(string s) => _s = s;

        public Dictionary<string, object?> File()
        {
            var result = new Dictionary<string, object?>(StringComparer.Ordinal);
            while (true)
            {
                Skip();
                if (_i >= _s.Length) return result;
                var name = Name();
                Skip();
                Expect('=');
                result[name] = Value();
            }
        }

        private object? Value()
        {
            Skip();
            if (_i >= _s.Length) throw Bad("end of file");
            var c = _s[_i];
            if (c == '{') return Table();
            if (c == '"' || c == '\'') return Str();
            if (c == '-' || c == '.' || char.IsDigit(c)) return Number();
            if (_s.AsSpan(_i).StartsWith("inf") || _s.AsSpan(_i).StartsWith("nan")) return Number();
            var word = Name();
            return word switch
            {
                "true" => true,
                "false" => false,
                "nil" => null,
                _ => throw Bad("unexpected " + word),
            };
        }

        private Dictionary<object, object?> Table()
        {
            Expect('{');
            var t = new Dictionary<object, object?>();
            double next = 1;
            while (true)
            {
                Skip();
                if (Peek('}')) { _i++; return t; }
                object key;
                if (Peek('['))
                {
                    _i++;
                    key = Value() ?? throw Bad("nil key");
                    Skip();
                    Expect(']');
                    Skip();
                    Expect('=');
                    t[key] = Value();
                }
                else if (IsNameStart(_s[_i]) && NameThenEquals())
                {
                    key = Name();
                    Skip();
                    Expect('=');
                    t[key] = Value();
                }
                else
                {
                    t[next++] = Value();
                }
                Skip();
                if (Peek(',') || Peek(';')) _i++;
                else if (!Peek('}')) throw Bad("expected , or }");
            }
        }

        // "name =" (a field) rather than a value such as true or nil
        private bool NameThenEquals()
        {
            var j = _i;
            while (j < _s.Length && IsNameChar(_s[j])) j++;
            while (j < _s.Length && char.IsWhiteSpace(_s[j])) j++;
            return j < _s.Length && _s[j] == '=' && (j + 1 >= _s.Length || _s[j + 1] != '=');
        }

        private string Str()
        {
            var quote = _s[_i++];
            var sb = new StringBuilder();
            while (true)
            {
                if (_i >= _s.Length) throw Bad("unfinished string");
                var c = _s[_i++];
                if (c == quote) return sb.ToString();
                if (c != '\\') { sb.Append(c); continue; }
                if (_i >= _s.Length) throw Bad("unfinished escape");
                var e = _s[_i++];
                switch (e)
                {
                    case 'n': sb.Append('\n'); break;
                    case 't': sb.Append('\t'); break;
                    case 'r': sb.Append('\r'); break;
                    case 'a': sb.Append('\a'); break;
                    case 'b': sb.Append('\b'); break;
                    case 'f': sb.Append('\f'); break;
                    case 'v': sb.Append('\v'); break;
                    case '\n': sb.Append('\n'); break;
                    case '\r': sb.Append('\n'); if (_i < _s.Length && _s[_i] == '\n') _i++; break;
                    default:
                        if (char.IsDigit(e))
                        {
                            var n = e - '0';
                            for (var k = 0; k < 2 && _i < _s.Length && char.IsDigit(_s[_i]); k++) n = n * 10 + (_s[_i++] - '0');
                            sb.Append((char)n);
                        }
                        else sb.Append(e);
                        break;
                }
            }
        }

        // decimal, exponent, hexadecimal, and what Lua writes for infinities and NaN (inf, -nan(ind))
        private double Number()
        {
            var start = _i;
            if (_s[_i] == '-') _i++;
            while (_i < _s.Length)
            {
                var c = _s[_i];
                if (char.IsLetterOrDigit(c) || c is '.' or '(' or ')') { _i++; continue; }
                if (c is '+' or '-' && _s[_i - 1] is 'e' or 'E') { _i++; continue; }
                break;
            }
            var text = _s[start.._i];
            var bare = text.TrimStart('-');
            if (bare.StartsWith("inf", StringComparison.OrdinalIgnoreCase))
                return text.StartsWith('-') ? double.NegativeInfinity : double.PositiveInfinity;
            if (bare.StartsWith("nan", StringComparison.OrdinalIgnoreCase)) return double.NaN;
            if (double.TryParse(text, NumberStyles.Float, CultureInfo.InvariantCulture, out var v)) return v;
            if (bare.StartsWith("0x", StringComparison.OrdinalIgnoreCase)
                && long.TryParse(bare[2..], NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var h))
                return text.StartsWith('-') ? -h : h;
            throw Bad("bad number " + text);
        }

        private string Name()
        {
            var start = _i;
            if (_i >= _s.Length || !IsNameStart(_s[_i])) throw Bad("expected a name");
            while (_i < _s.Length && IsNameChar(_s[_i])) _i++;
            return _s[start.._i];
        }

        // blanks and comments ("-- ..." to the end of the line, "--[[ ... ]]")
        private void Skip()
        {
            while (_i < _s.Length)
            {
                var c = _s[_i];
                if (char.IsWhiteSpace(c) || c == '﻿') { _i++; continue; }
                if (c == '-' && _i + 1 < _s.Length && _s[_i + 1] == '-')
                {
                    if (_i + 3 < _s.Length && _s[_i + 2] == '[' && _s[_i + 3] == '[')
                    {
                        var end = _s.IndexOf("]]", _i + 4, StringComparison.Ordinal);
                        _i = end < 0 ? _s.Length : end + 2;
                    }
                    else
                    {
                        var end = _s.IndexOf('\n', _i);
                        _i = end < 0 ? _s.Length : end + 1;
                    }
                    continue;
                }
                break;
            }
        }

        private bool Peek(char c) => _i < _s.Length && _s[_i] == c;

        private void Expect(char c)
        {
            if (!Peek(c)) throw Bad("expected " + c);
            _i++;
        }

        private static bool IsNameStart(char c) => char.IsLetter(c) || c == '_';
        private static bool IsNameChar(char c) => char.IsLetterOrDigit(c) || c == '_';

        private FormatException Bad(string why) => new("Lua table at " + _i + ": " + why);
    }
}
