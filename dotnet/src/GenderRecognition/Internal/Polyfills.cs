#if NETSTANDARD2_0
namespace System.Runtime.CompilerServices
{
    // Lets the C# compiler use `init` property setters on .NET Standard 2.0.
    internal static class IsExternalInit
    {
    }
}
#endif
