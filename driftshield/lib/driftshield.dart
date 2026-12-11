/// DriftShield keeps apps working when a backend API changes the shape of its JSON.
///
/// Declare what you expect with [Dg] schemas (or read existing maps with [SafeJson]), parse
/// with a [DriftShield] guard, and get typed data plus a list of what drifted.
library;

export 'src/fields.dart' show DgFields;
export 'src/guard.dart'
    show
        DgIssueSummaryEntry,
        DgIssuesSummary,
        DgMode,
        DgParseContext,
        DgResult,
        DriftCallback,
        DriftShield;
export 'src/issue.dart' show DgContext, DgIssue, DgIssueKind, DriftException;
export 'src/json_read.dart' show DgReadValue, dgRead, dgReadWith;
export 'src/keys.dart'
    show DgKeyStyle, ResolveVia, ResolvedKey, normalizeKey, resolveKey;
export 'src/remote_aliases.dart'
    show
        DgFetch,
        DgStorage,
        MemoryStorage,
        RemoteAliases,
        RemoteAliasesSource,
        RemoteAliasesState,
        RemoteAliasesStatus,
        ValidatedAliases,
        validateAliasMap;
export 'src/safe_json.dart' show SafeJson;
export 'src/schema.dart'
    show
        Dg,
        DgAny,
        DgBoolean,
        DgCustom,
        DgDate,
        DgEnum,
        DgInteger,
        DgKind,
        DgList,
        DgLiteral,
        DgMap,
        DgNumber,
        DgObject,
        DgSchema,
        DgString,
        DgUnion;
