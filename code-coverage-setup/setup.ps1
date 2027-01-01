dotnet --version        # should print 10.x
pwsh --version          # should print 7.x

# 2. global.json must NOT contain "test": { "runner": "Microsoft.Testing.Platform" }

# 3. Local tools (creates .config/dotnet-tools.json)
dotnet new tool-manifest            # skip if .config/dotnet-tools.json exists
dotnet tool install dotnet-reportgenerator-globaltool
dotnet tool install dotnet-stryker

# 4. Add coverlet.collector to every test project
Get-ChildItem server/test -Recurse -Filter *.csproj |
  ForEach-Object { dotnet add $_.FullName package coverlet.collector }

# 5. Check runner and Test SDK versions in one test project
dotnet list server/test/<AnyTestProject> package
#    xunit.runner.visualstudio should be 2.8.x or 3.x; Microsoft.NET.Test.Sdk should be 17.x.
#    Upgrade them if older (xunit and Moq stay as they are).

# 6. Commit the scaffolding (the gate fails on any uncommitted non-test change)
git add .github .vscode eng .config .gitignore server/test
git commit -m "Add test-coverage automation scaffolding"

pwsh -NoProfile -File eng/coverage/coverage.ps1 -SaveBaseline
pwsh -NoProfile -File eng/coverage/gate.ps1