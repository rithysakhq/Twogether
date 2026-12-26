using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using Twogether.Letters;

namespace Twogether;

internal sealed class Vault
{
    private readonly string folder;
    private readonly string filePath;

    internal Vault(string folder)
    {
        this.folder = folder;
        filePath = Path.Combine(folder, "letters.v1");
    }

    internal static Vault Local() => new(Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Twogether", "LocalDemo"));

    public LocalState? Load()
    {
        if (!File.Exists(filePath)) return null;
        var bytes = ProtectedData.Unprotect(File.ReadAllBytes(filePath), null, DataProtectionScope.CurrentUser);
        try { return JsonSerializer.Deserialize<LocalState>(bytes, Contract.Json); }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }

    public void Save(LocalState state)
    {
        Directory.CreateDirectory(folder);
        var bytes = JsonSerializer.SerializeToUtf8Bytes(state, Contract.Json);
        try
        {
            var ciphertext = ProtectedData.Protect(bytes, null, DataProtectionScope.CurrentUser);
            File.WriteAllBytes(filePath + ".new", ciphertext);
            File.Move(filePath + ".new", filePath, true);
        }
        finally { CryptographicOperations.ZeroMemory(bytes); }
    }

    public void Clear()
    {
        File.Delete(filePath + ".new");
        File.Delete(filePath);
    }
}
