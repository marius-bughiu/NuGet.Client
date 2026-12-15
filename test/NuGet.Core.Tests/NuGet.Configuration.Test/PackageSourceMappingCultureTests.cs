// Copyright (c) .NET Foundation. All rights reserved.
// Licensed under the Apache License, Version 2.0. See License.txt in the project root for license information.

using System.Collections.Generic;
using System.Globalization;
using Xunit;

namespace NuGet.Configuration.Test
{
    public class PackageSourceMappingCultureTests
    {
        [Theory]
        [InlineData("ImageKit", "imagekit", "imagekit")]
        [InlineData("imagekit.*", "ImageKit.Tools", "imagekit.*")]
        public void MappingAndPatternMatchOrdinaryIdsUnderTurkishCulture(string pattern, string id, string expectedPattern)
        {
            var previousCulture = CultureInfo.CurrentCulture;
            try
            {
                CultureInfo.CurrentCulture = CultureInfo.GetCultureInfo("tr-TR");
                var mapping = new PackageSourceMapping(new Dictionary<string, IReadOnlyList<string>>
                {
                    ["general"] = new[] { "*" },
                    ["specialized"] = new[] { "ImageKit.Tooling.*" },
                    ["catalog"] = new[] { pattern }
                });

                Assert.Equal("catalog", Assert.Single(mapping.GetConfiguredPackageSources(id)));
                Assert.Equal(expectedPattern, mapping.SearchForPattern(id));
                Assert.Equal("general", Assert.Single(mapping.GetConfiguredPackageSources("Unrelated.Tools")));
                Assert.Equal("*", mapping.SearchForPattern("Unrelated.Tools"));
            }
            finally
            {
                CultureInfo.CurrentCulture = previousCulture;
            }
        }
    }
}
