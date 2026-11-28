import XCTest
@testable import MacSciriat

final class DockerParsingTests: XCTestCase {
    // Output reale di `docker system df -v --format '{{json .Images}}'` (Docker 29.9.3).
    private let imagesJSON = """
    [{"Containers":"0","CreatedAt":"2026-03-01 23:03:44 +0100 CET","CreatedSince":"8 months ago","Digest":"","ID":"sha256:f3389e27299c6264630c8bdefd49f4664f40fd17de3fd721fa8ecb3226689e6c","Repository":"nanoclaw-agent","SharedSize":"32B","Size":"2.46GB","Tag":"latest","UniqueSize":"2.46GB"},
     {"Containers":"0","CreatedAt":"2026-01-28 02:18:09 +0100 CET","CreatedSince":"10 months ago","Digest":"","ID":"sha256:25109184c71bdad752c8312a8623239686a9a2071e8825f20acb8f2198c3f659","Repository":"alpine","SharedSize":"0B","Size":"13.6MB","Tag":"latest","UniqueSize":"13.56MB"},
     {"Containers":"1","CreatedAt":"2025-07-11 10:41:35 +0200 CEST","CreatedSince":"16 months ago","Digest":"","ID":"sha256:9b0e9d788816d722703eae57ebf8b4d52ad98e02b76f0362d5a040ef46902ef7","Repository":"traefik","SharedSize":"0B","Size":"272MB","Tag":"latest","UniqueSize":"272.1MB"},
     {"Containers":"1","CreatedAt":"2025-06-18 20:15:08 +0200 CEST","CreatedSince":"17 months ago","Digest":"","ID":"sha256:3cd4d08ff918d53516b32c2e2a6188bdf60efd25a68ca036dbda30de6ef3a281","Repository":"docker.n8n.io/n8nio/n8n","SharedSize":"32B","Size":"1.66GB","Tag":"latest","UniqueSize":"1.661GB"},
     {"Containers":"0","CreatedSince":"2 days ago","ID":"sha256:abcdef1234567890","Repository":"<none>","Size":"120MB","Tag":"<none>","UniqueSize":"80MB"}]
    """

    func testSizeParsing() {
        XCTAssertEqual(DockerSize.parse("2.46GB"), 2_460_000_000)
        XCTAssertEqual(DockerSize.parse("13.56MB"), 13_560_000)
        XCTAssertEqual(DockerSize.parse("12.3kB (virtual 217MB)"), 12_300)
        XCTAssertEqual(DockerSize.parse("32B"), 32)
        XCTAssertNil(DockerSize.parse("N/A"))
        XCTAssertNil(DockerSize.parse(nil))
    }

    func testImagesDecodeAndUsage() throws {
        var images = try JSONDecoder().decode([DockerImage].self, from: Data(imagesJSON.utf8))
        XCTAssertEqual(images.count, 5)

        let containers = [
            DockerContainer(id: "ba89d62f9885", names: "n8n-n8n-1", image: "docker.n8n.io/n8nio/n8n",
                            status: "Up", size: nil, createdSince: nil),
            DockerContainer(id: "1f07f30e1b88", names: "n8n-traefik-1", image: "traefik",
                            status: "Up", size: nil, createdSince: nil),
        ]
        for i in images.indices {
            images[i].usedBy = containers.filter { images[i].isUsed(by: $0) }.map(\.names)
        }
        let byName = Dictionary(uniqueKeysWithValues: images.map { ($0.displayName, $0) })

        XCTAssertEqual(byName["traefik:latest"]?.usedBy, ["n8n-traefik-1"])
        XCTAssertEqual(byName["docker.n8n.io/n8nio/n8n:latest"]?.usedBy, ["n8n-n8n-1"])
        XCTAssertEqual(byName["nanoclaw-agent:latest"]?.isInUse, false)
        XCTAssertEqual(byName["alpine:latest"]?.isInUse, false)
        XCTAssertEqual(byName["alpine:latest"]?.reclaimableBytes, 13_560_000)

        // Riferimento per rmi: per nome se ha un tag, per ID se orfana
        XCTAssertEqual(byName["nanoclaw-agent:latest"]?.removalReference, "nanoclaw-agent:latest")
        let orphan = try XCTUnwrap(images.first { $0.isDangling })
        XCTAssertEqual(orphan.removalReference, "abcdef123456")
        XCTAssertEqual(orphan.reclaimableBytes, 80_000_000)
        XCTAssertEqual(orphan.sizeBytes, 120_000_000)
    }
}
