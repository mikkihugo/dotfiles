{
  description = "One-off Hydra build of the 9router npm CLI tarball from the fork";

  # The live Hydra evaluator only admits flake sources it has registered, and
  # the fork lives on GitHub. This flake is the registered carrier: it pins the
  # fork commit and re-exports its npm-cli job unchanged.
  inputs.ninerouter.url = "github:mikkihugo/9router/04e01f51dff1d0c462feacf4a7ee30383f377029";

  outputs = {ninerouter}: {
    hydraJobs.npm-cli = ninerouter.hydraJobs.npm-cli;
  };
}
