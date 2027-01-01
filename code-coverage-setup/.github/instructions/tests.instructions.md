---
applyTo: "server/test/**"
---
# Unit test conventions

## Location
- Put tests in the EXISTING test project under server/test that references the production project. Never create new test projects.
- One test class per production class, named `{ClassName}Tests`, in namespace `{ProductionNamespace}.Tests`
  (or match the existing pattern in that project), mirroring the production folder structure.
- If no test project references the production project, stop and report it.

## Versions (hard constraints)
- Target framework: .NET 10. Modern C# syntax is fine in test code.
- xUnit **2.2.0**: use [Fact], [Theory], [InlineData], [MemberData], Assert.*, Assert.ThrowsAsync,
  IAsyncLifetime, ITestOutputHelper.
  Do NOT use Assert.Equivalent, Assert.Multiple, TestContext, Assert.Skip, or any xunit.v3 API.
- Moq **4.8.1**: use Setup, Returns, ReturnsAsync(value), ThrowsAsync, Callback, It.Is, It.IsAny,
  Verify, Times, SetupSequence, MockBehavior.
  Do NOT use It.IsAnyType, Capture.In, or anything added after 4.8. Capture arguments with Callback.
- If Moq throws TypeLoadException or a proxy error for a type, report "not mockable with Moq 4.8.1".
- Never add, remove or upgrade NuGet packages or edit .csproj files.

## Style
- Test names: `Method_Scenario_ExpectedResult`.
- Arrange / Act / Assert sections separated by blank lines.
- Mock only direct dependencies behind interfaces. Never mock the class under test, DTOs or value objects.
- Every test asserts an observable outcome: return value, state change, thrown exception,
  or a Verify on a side effect that IS the behavior under test.
- Use [Theory] + [InlineData] for input variations instead of copy-pasted [Fact]s.
- No DateTime.Now, Guid.NewGuid(), Random, Thread.Sleep, real file system, network or database.
  Use TimeProvider or other injected abstractions if the production code accepts them.
- Tests are independent: no shared mutable static state, no ordering assumptions.
- Before writing, read existing tests in the same project and follow their patterns.