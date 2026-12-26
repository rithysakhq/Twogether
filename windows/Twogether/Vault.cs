using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using Twogether.Letters;

namespace Twogether;

internal static class Vault
{
    private static readonly string Folder = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Twogether", "LocalDemo");
    private static readonly string FilePath = Path.Combine(Folder, "letters.v1");

    public static LocalState? Load()
    {
        if (!File.Exists(FilePath)) return null;
        var bytes = ProtectedData.Unprotect(File.ReadAllBytes(FilePath), null, DataProtectionScope.CurrentUser);
        try { return JsonSerializer.Deserialize<LocalState>(bytes, Contract.Json); }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }

    public static void Save(LocalState state)
    {
        Directory.CreateDirectory(Folder);
        var bytes = JsonSerializer.SerializeToUtf8Bytes(state, Contract.Json);
        try
        {
            var ciphertext = ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(FilePath + ".new", ciphertext);
            File.Move(FilePath + ".new", FilePath, true);
        }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }

    public static void Clear()
    {
        File.Delete(FilePath + ".new");
        File.Delete(FilePath);
    }
}
