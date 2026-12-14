// Copyright (c) .NET Foundation. All rights reserved.
// Licensed under the Apache License, Version 2.0. See License.txt in the project root for license information.

using System;
using System.Net;
using System.Net.Http;
using System.Threading.Tasks;
using Moq;
using NuGet.Configuration;
using Xunit;

namespace NuGet.Protocol.Tests
{
    public class PackageSourceCredentialScopeTests
    {
        [Fact]
        public async Task OutOfScopeChallengeDoesNotPromptTheSourceCredentialProvider()
        {
            var source = new PackageSource("https://catalog.example/index.json");
            var provider = new Mock<ICredentialService>(MockBehavior.Strict);
            provider.SetupGet(service => service.HandlesDefaultCredentials).Returns(true);
            using var transport = new HttpClientHandler();
            using var resource = new HttpRequestMessage(HttpMethod.Get, "https://mirror.example/catalog");
            using var handler = new HttpSourceAuthenticationHandler(source, transport, provider.Object)
            {
                InnerHandler = new LambdaMessageHandler(_ => new HttpResponseMessage(HttpStatusCode.Unauthorized)
                {
                    RequestMessage = resource
                })
            };
            using var client = new HttpClient(handler);
            using var response = await client.GetAsync(source.SourceUri);

            Assert.Equal(HttpStatusCode.Unauthorized, response.StatusCode);
        }

        [Theory]
        [InlineData("https://CATALOG.example:443/packages", true)]
        [InlineData("https://mirror.example/packages", false)]
        [InlineData("https://catalog.example:444/packages", false)]
        [InlineData("http://catalog.example:443/packages", false)]
        public void HandlerScopesCredentialLookupToSourceOrigin(string location, bool inScope)
        {
            var source = new PackageSource("https://catalog.example/index.json");
            using var client = new HttpClientHandler();
            using var handler = new HttpSourceAuthenticationHandler(source, client, credentialService: null);
            var cache = Assert.IsType<HttpSourceCredentials>(client.Credentials);
            var marker = new NetworkCredential();
            cache.Credentials = marker;

            var result = ((ICredentials)cache).GetCredential(new Uri(location), "Basic");

            Assert.Same(inScope ? marker : null, result);
        }
    }
}
