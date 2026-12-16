using PollisKnowledge
using Test
import TOML

const PK = PollisKnowledge

# The expected values are worked out by hand from the rules the docstrings state, not from the code.

@testset "PollisKnowledge" begin
	@testset "Catalogue" begin
		ids = [entry["id"] for entry in PK.catalogue()]
		# The twelve books, by their shelves, then the 56 articles
		@test ids[1:12] == ["probabilistic_machine_learning", "probabilistic_machine_learning_advanced",
			"introduction_to_machine_learning_systems", "scaling_machine_learning_systems", "dive_into_deep_learning",
			"understanding_deep_learning", "natural_language_processing", "speech_and_language_processing",
			"algorithms_for_optimization", "algorithms_for_decision_making", "reinforcement_learning",
			"algorithms_for_validation"]
		@test length(ids) == 68 && allunique(ids)
		@test [entry["type"] for entry in PK.catalogue()] == [fill("Book", 12); fill("Article", 56)]
		books = PK.catalogue()[1:12]
		@test unique(entry["shelf"] for entry in books) == ["Machine Learning", "Deep Learning", "Natural Language Processing",
			"Optimisation", "Decision Making", "Validation"]
		@test [entry["id"] for entry in books if get(entry, "code", nothing) == "Julia"] == ["algorithms_for_optimization",
			"algorithms_for_decision_making", "algorithms_for_validation"]
		keys = ["id", "reference", "title", "type", "edition", "authors", "publisher", "year", "subject", "format", "licence", "licence_url", "page", "revision", "size_mb"]
		@test all(entry -> all(key -> haskey(entry, key), keys), PK.catalogue())
		@test PK.catalogue_entry("dive_into_deep_learning")["format"] == "markdown"
		@test PK.catalogue_entry("recurrentlayers")["packages"] == ["RecurrentLayers.jl", "LuxRecurrentLayers.jl"]
		@test_throws ErrorException PK.catalogue_entry("islp")
	end

	@testset "Artifacts" begin
		# Every text has its artifact, and only they have one, but a text whose authors keep its rights: it is downloaded
		# from their site, checked by its SHA-256
		from_authors = [entry["id"] for entry in PK.catalogue() if PK.from_authors(entry["id"])]
		@test from_authors == ["speech_and_language_processing"]
		@test Set(Base.keys(TOML.parsefile(PK.ARTIFACTS_FILE))) == setdiff(Set(entry["id"] for entry in PK.catalogue()), from_authors)
		@test all(id -> PK.text_hash(id) === nothing && length(PK.catalogue_entry(id)["sha256"]) == 64 &&
			startswith(PK.catalogue_entry(id)["download"], "https://"), from_authors)
		# A text converted from its sources comes with its PDF to read, as its authors publish it
		@test [entry["id"] for entry in PK.catalogue() if haskey(entry, "pdf")] == [entry["id"] for entry in PK.catalogue() if entry["format"] == "markdown"]
	end

	@testset "Covers" begin
		books = filter(entry -> entry["type"] == "Book", PK.catalogue())
		@test all(entry -> isfile(PK.cover(entry["id"])), books)
		@test basename(PK.cover("algorithms_for_decision_making")) == "algorithms_for_decision_making.jpg"
		# Every book is printed, but two drafts: Scaling Machine Learning Systems and Speech and Language Processing
		@test all(entry -> startswith(entry["hard_copy"], "https://"), filter(entry -> haskey(entry, "hard_copy"), books))
		@test [entry["id"] for entry in books if !haskey(entry, "hard_copy")] == ["scaling_machine_learning_systems",
			"speech_and_language_processing"]
		@test PK.cover("manifolds") === nothing
	end

	@testset "Prose of a section" begin
		text = "```{.python .input}\n%%tab pytorch\nimport torch\n```\n\n# Title\n:label:`sec_t`\n\n:begin_tab:`mxnet`\nMX text\n:end_tab:\n\n:begin_tab:`pytorch`\nTorch text\n:end_tab:\nEnd."
		@test PK.d2l_prose(text) == ["", "# Title", ":label:`sec_t`", "", "", "Torch text", "End."]
		@test PK.d2l_title(PK.d2l_prose(text)) == "Title"
	end

	@testset "Labels" begin
		section = "# Softmax Regression\n:label:`sec_softmax`\n\n![A network.](../img/x.svg)\n:width:`300px`\n:label:`fig_net`\n\n\$\$y = x\$\$\n:eqlabel:`eq_y`\n\n| a | b |\n|---|---|\n:label:`tab_ab`"
		labels = PK.d2l_labels!(Dict{String, String}(), section)
		PK.d2l_labels!(labels, "# Linear Networks\n:label:`chap_linear`\n\n\$\$a = b,\$\$ :eqlabel:`eq_ab`")
		@test labels == Dict(
			"sec_softmax" => "the section “Softmax Regression”",
			"fig_net" => "the figure “A network”",
			"eq_y" => "an equation of the section “Softmax Regression”",
			"tab_ab" => "a table of the section “Softmax Regression”",
			"chap_linear" => "the chapter “Linear Networks”",
			"eq_ab" => "an equation of the section “Linear Networks”")
	end

	@testset "Markdown of a section" begin
		labels = Dict("sec_softmax" => "the section “Softmax Regression”", "fig_net" => "the figure “A network”",
			"eq_y" => "an equation of the section “Softmax Regression”")
		citations = Dict("Nair.Hinton.2010" => (; names = "Nair and Hinton", year = "2010"))
		text = "# MLP\n:label:`sec_mlp`\n\nIn :numref:`sec_softmax`, see :numref:`fig_net` and :eqref:`eq_y`.\nReLU :cite:`Nair.Hinton.2010,Unknown.2020` as :citet:`Nair.Hinton.2010` showed.\n\n![An MLP.](../img/mlp.svg)\n:label:`fig_mlp`\n\n[**The sigmoid**] maps\n(**to (0, 1).**)\n\n\n\n:numref:`sec_missing` ends, as :ref:`sec_softmax` and :numref:``sec_softmax`` say.\n\$\$a = b,\$\$ :eqlabel:`eq_ab`\nEquation :eqref:`eq_y` holds."
		@test PK.d2l_markdown(text, labels, citations) ==
			"# MLP\n\nIn the section “Softmax Regression”, see the figure “A network” and an equation of the section “Softmax Regression”.\nReLU (Nair and Hinton 2010; Unknown.2020) as Nair and Hinton (2010) showed.\n\n*Figure: An MLP.*\n\nThe sigmoid maps\nto (0, 1).\n\nanother section ends, as the section “Softmax Regression” and the section “Softmax Regression” say.\n\$\$a = b,\$\$\nAn equation of the section “Softmax Regression” holds.\n"
	end

	@testset "Citations" begin
		bib = """@InProceedings{ Nair.Hinton.2010,
		  title = {Rectified linear units},
		  author = {Nair, Vinod and Hinton, Geoffrey E},
		  year = {2010}
		}

		@Article{ Scholkopf.2002,
		  author = {Bernhard Sch{\\"o}lkopf and Mart{\\'\\i}nez, Ana and others},
		  year = 2002
		}
		@Misc{ NoAuthor,
		  title = {x}
		}"""
		@test PK.bib_citations(bib) == Dict(
			"Nair.Hinton.2010" => (; names = "Nair and Hinton", year = "2010"),
			"Scholkopf.2002" => (; names = "Schölkopf, Martínez and others", year = "2002"))
		@test [PK.latex_text(text) for text in ["Gau{\\ss}", "Fran\\c{c}ois", "Erd\\H{o}s", "{van der Maaten}"]] ==
			["Gauß", "François", "Erdős", "van der Maaten"]
	end

	@testset "Tables of contents" begin
		text = "Intro\n\n```toc\n:maxdepth: 1\n\nchapter_preface/index\n```\n\n```toc\n:maxdepth: 2\n:numbered:\n\nchapter_introduction/index\nchapter_mlp/index.md\n```"
		@test PK.d2l_toc(text) == [(; entry = "chapter_preface/index", numbered = false),
			(; entry = "chapter_introduction/index", numbered = true), (; entry = "chapter_mlp/index", numbered = true)]
	end
end
