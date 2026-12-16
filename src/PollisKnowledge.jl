"""
	PollisKnowledge

Openly licensed texts that Pollis searches as a collection of its own, the Knowledge Base, beside the collections of
Compose > Retrieval-Augmented Generation, so that Ask Pollis can answer from them: books, lecture notes, reports,
manuals and other written works. Each text is an artifact of the package, downloaded the first time it is asked for,
with its licence:

```julia
import PollisKnowledge as PK
PK.catalogue()                                   # the texts
PK.documents("algorithms_for_decision_making")   # downloads the text once, then lists its documents
PK.licence("algorithms_for_decision_making")     # its authors, source and licence
PK.cover("algorithms_for_decision_making")       # the path of its cover
PK.reading("dive_into_deep_learning")          # the file to read: its PDF, as its authors publish it
```

The texts are those whose licence lets them be shared; a text converted from its sources, such as Dive into Deep
Learning from its Markdown without its code, says what it changes, as its licence asks. A text whose authors keep its
rights but let it be read freely, such as Speech and Language Processing, is not in a release of the package: it is
downloaded from its authors' site, on the computer that reads it, and checked by its SHA-256. Pollis keeps the passages and
the embeddings of a text in its own index, made on the computer with the embedding model chosen there.
"""
module PollisKnowledge

import TOML
import Downloads
import SHA
using Artifacts: artifact_exists, artifact_hash
using Pkg.Artifacts: ensure_artifact_installed
using Scratch: @get_scratch!

"""The catalogue of the texts, `data/catalogue.toml`."""
const CATALOGUE_FILE = joinpath(dirname(@__DIR__), "data", "catalogue.toml")
include_dependency(CATALOGUE_FILE)
const CATALOGUE = TOML.parsefile(CATALOGUE_FILE)["texts"]

"""The artifacts of the texts, one per text, named by its id."""
const ARTIFACTS_FILE = joinpath(dirname(@__DIR__), "Artifacts.toml")

"""
	catalogue()

The entries of the catalogue, one per text, in its order: id, reference (the key of its work in PollisReferences.jl,
with its abstract, key words and classifications), title, type (Book, Lecture Notes, Report, Manual...),
edition, authors, publisher, year, subject, format ("pdf" or "markdown"), licence, licence_url, page (the text's page
on its authors' site), revision, size_mb and, for some, packages (the Julia packages the text is about), download
(where the build fetched it from) and changes (what the artifact leaves out of the text, or changes in it). A
published book has cover (its file, see `cover`), cover_from (where its authors show it) and hard_copy (its
publisher's page, where the printed book is sold). A book the Library of Congress catalogues has its subject
headings as subject, with subject_from = "LCSH", and lccn, the number of its record (lccn.loc.gov/<lccn>), which its
classification in PollisReferences.jl comes from; record_edition names the edition of the record when it is not that
of the text. A book has shelf, the group the Knowledge Base shows its card in, and, when it gives its algorithms in
code, code, the language of that code ("Julia"). A text downloaded from its authors' site has from_authors = true and
sha256, that of the file at download.
"""
catalogue() = CATALOGUE

"""The entry of the catalogue of the text `id`."""
function catalogue_entry(id)
	index = findfirst(entry -> entry["id"] == String(id), CATALOGUE)
	index === nothing && error("No text $(id) in PollisKnowledge: it has $(join([entry["id"] for entry in CATALOGUE], ", ")).")
	CATALOGUE[index]
end

"""The hash of the artifact of the text `id`, or nothing when the package has none for it."""
function text_hash(id)
	catalogue_entry(id)
	isfile(ARTIFACTS_FILE) ? artifact_hash(String(id), ARTIFACTS_FILE) : nothing
end

"""
	cover(id)

The path of the cover of the text `id`, as its authors show it on its page, which comes with the package; nothing for
a text without one.
"""
function cover(id)
	file = get(catalogue_entry(id), "cover", nothing)
	file === nothing ? nothing : joinpath(dirname(@__DIR__), "data", "covers", file)
end

"""
	from_authors(id)

Whether the text `id` is downloaded from its authors' site, whose rights they keep: it has no artifact.
"""
from_authors(id) = get(catalogue_entry(id), "from_authors", false)

"""The folder of the text `id` from its authors' site, on this computer: a scratch space of the package, by revision."""
authors_folder(id) = joinpath(@get_scratch!("texts"), String(id), catalogue_entry(id)["revision"])

"""
	downloaded(id)

Whether the text `id` is on this computer: its artifact downloaded, or its file from its authors' site.
"""
function downloaded(id)
	from_authors(id) && return isfile(joinpath(authors_folder(id), "contents.toml"))
	hash = text_hash(id)
	hash !== nothing && artifact_exists(hash)
end

"""
The folder of the text `id` from its authors' site, downloaded the first time: its file, unchanged, checked by its
SHA-256, `LICENCE.md` and `contents.toml`, written last, when the rest is there.
"""
function fetch_from_authors(id)
	entry = catalogue_entry(id)
	folder = authors_folder(id)
	isfile(joinpath(folder, "contents.toml")) && return folder
	mkpath(folder)
	file = joinpath(folder, "$(entry["id"]).pdf")
	Downloads.download(entry["download"], file * ".part")
	sha = bytes2hex(open(SHA.sha256, file * ".part"))
	if sha != entry["sha256"]
		rm(file * ".part")
		error("$(entry["title"]): the file at $(entry["download"]) is not the one PollisKnowledge names (its SHA-256 is " *
			"$(sha)): its authors may have published a newer draft, which a newer PollisKnowledge.jl will name.")
	end
	mv(file * ".part", file; force = true)
	authors = entry["authors"]
	by = length(authors) <= 2 ? join(authors, " and ") : join(authors[1:(end - 1)], ", ") * " and " * last(authors)
	write(joinpath(folder, "LICENCE.md"), """
		# $(entry["title"]), $(entry["edition"])

		By $(by). $(entry["publisher"]), $(entry["year"]). $(entry["page"])

		$(entry["licence"]), by its authors, who let it be read freely on their site. PollisKnowledge.jl does not
		distribute it: it was downloaded from their site, unchanged, on this computer.

		Source: $(entry["download"]). SHA-256: $(sha).
		""")
	open(joinpath(folder, "contents.toml"), "w") do io
		TOML.print(io, Dict("documents" => [Dict("file" => basename(file), "title" => entry["title"], "kind" => "pdf")]))
	end
	return folder
end

"""
	path(id)

The folder of the text `id`: its files, `contents.toml` and `LICENCE.md`. The text is downloaded the first time, from
the release of PollisKnowledge.jl that holds it, not from a server of Julia packages, which does not have it; or, for
a text whose authors keep its rights, from their site.
"""
function path(id)
	from_authors(id) && return fetch_from_authors(id)
	text_hash(id) === nothing && error("PollisKnowledge has no artifact of $(catalogue_entry(id)["title"]) yet.")
	try
		ensure_artifact_installed(String(id), ARTIFACTS_FILE; pkg_server_eligible = false)
	catch failure
		# A Pkg older than the keyword tries the server first, then the release
		failure isa MethodError || rethrow()
		ensure_artifact_installed(String(id), ARTIFACTS_FILE)
	end
end

"""
	documents(id)

The documents of the text `id`, in their order, each `(; file, title, kind)`: its path, its title and its kind, "pdf"
or "markdown". A text in PDF is one document, which Pollis cuts by its bookmarks; one from Markdown has a document
for each section. The text is downloaded the first time.
"""
function documents(id)
	folder = path(id)
	[(; file = joinpath(folder, entry["file"]), title = entry["title"], kind = entry["kind"])
	 for entry in TOML.parsefile(joinpath(folder, "contents.toml"))["documents"]]
end

"""
	reading(id)

The file to read of the text `id`: the book as its authors publish it, for a text whose documents were converted from
its sources, such as the PDF of Dive into Deep Learning, which Pollis opens but does not index; otherwise its first
document. The text is downloaded the first time.
"""
function reading(id)
	folder = path(id)
	contents = TOML.parsefile(joinpath(folder, "contents.toml"))
	haskey(contents, "reading") || return first(documents(id))
	entry = contents["reading"]
	(; file = joinpath(folder, entry["file"]), title = entry["title"], kind = entry["kind"])
end

"""
	licence(id)

The text of `LICENCE.md` of the text `id`: its authors, where it comes from, what it changes, and its licence.
"""
licence(id) = read(joinpath(path(id), "LICENCE.md"), String)

include("markdown.jl")

end
