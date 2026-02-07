defmodule Sigil.MixProject do
  use Mix.Project

  def project do
    [
      app: :sigil,
      version: "0.1.0",
      elixir: "~> 1.19",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  # Run "mix help compile.app" to learn about applications.
  def application do
    [
      extra_applications: [:logger]
    ]
  end

  # Run "mix help deps" to learn about dependencies.
  defp deps do
    [
      {:zoi, "~> 0.17"},
      {:spark, "~> 2.4"}
    ]
  end
end
