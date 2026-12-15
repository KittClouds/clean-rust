// Deletes a named AppContainer profile. Kept separate from AppContainerLauncher.cs so the launcher
// source, and the hash recorded for it in the isolation receipt, do not change.
using System.Runtime.InteropServices;

public static class GrAppContainerTeardown
{
    [DllImport("userenv.dll", CharSet = CharSet.Unicode)]
    static extern int DeleteAppContainerProfile(string name);

    // Returns the HRESULT. Zero is success.
    public static int Delete(string name)
    {
        return DeleteAppContainerProfile(name);
    }
}
