# Citation

## Citing CDRPipe

If you use CDRPipe in your research, please cite:

> Niyonkuru E, Khan U, Tang X, Almonte L, Chun E, Ametepe B, Pereda Serras C, Oskotsky B,
> Gaudilliere B, Stevenson DK, Neely J, Giudice LC, Oskotsky T, Sirota M.
> **Integrating single-cell and bulk transcriptomic perturbation resources reveals complementary
> therapeutic spaces for drug repurposing.** *bioRxiv* 2026.07.17.739227 (2026).
> doi: [10.64898/2026.07.17.739227](https://doi.org/10.64898/2026.07.17.739227)

[:material-file-document: Read on bioRxiv](https://www.biorxiv.org/content/10.64898/2026.07.17.739227v1){ .md-button }
[:material-library: PubMed Central](https://pmc.ncbi.nlm.nih.gov/articles/PMC13419695/){ .md-button }

??? quote "BibTeX"

    ```bibtex
    @article{niyonkuru2026cdrpipe,
      title   = {Integrating single-cell and bulk transcriptomic perturbation resources
                 reveals complementary therapeutic spaces for drug repurposing},
      author  = {Niyonkuru, Enock and Khan, Umair and Tang, Xinyu and Almonte, Luis
                 and Chun, Esther and Ametepe, Blaise and Pereda Serras, Clara
                 and Oskotsky, Boris and Gaudilliere, Brice and Stevenson, David K.
                 and Neely, Jessica and Giudice, Linda C. and Oskotsky, Tomiko
                 and Sirota, Marina},
      journal = {bioRxiv},
      year    = {2026},
      doi     = {10.64898/2026.07.17.739227},
      url     = {https://www.biorxiv.org/content/10.64898/2026.07.17.739227v1}
    }
    ```

## About the study

The paper applied CDRPipe to 233 curated disease signatures from GEO and CREEDS, evaluating
performance against known drug–disease associations from Open Targets.

Single-cell-derived pseudo-bulk profiles recovered more annotated therapeutics than microarray
profiles (median recall 50.0% against 6.2%), though the authors note this partly reflects
differences in drug library composition and clinical annotation coverage. The two resources
overlapped in only 3.5% of recovered drugs, which is the paper's central argument for integrating
across independent perturbation resources rather than relying on one.

Case studies in autoimmune disease and endometriosis showed CDRPipe recovering clinically relevant
therapies while exposing technology-dependent patterns of discovery.

## Authors

| Author | Role | Contact |
|--------|------|---------|
| Enock Niyonkuru | Author, Maintainer | [enock.niyonkuru@ucsf.edu](mailto:enock.niyonkuru@ucsf.edu) |
| Xinyu Tang | Author | [Xinyu.Tang@ucsf.edu](mailto:Xinyu.Tang@ucsf.edu) |
| Umair Khan | Author | [Umair.Khan@ucsf.edu](mailto:Umair.Khan@ucsf.edu) |
| Tomiko Oskotsky | Author | [Tomiko.Oskotsky@ucsf.edu](mailto:Tomiko.Oskotsky@ucsf.edu) |
| Marina Sirota | Author | [Marina.Sirota@ucsf.edu](mailto:Marina.Sirota@ucsf.edu) |

Bakar Computational Health Sciences Institute, University of California, San Francisco.

## Data sources

CDRPipe builds on two public perturbation resources. Please cite them as well when your work
depends on them.

- **Connectivity Map (CMap)** — Broad Institute
- **Tahoe-100M** — large-scale single-cell perturbation atlas

## License

CDRPipe is released under the MIT License. See
[LICENSE](https://github.com/enockniyonkuru/drug_repurposing/blob/main/CDRPipe/LICENSE) in the
repository.

## Related repositories

- [drug_repurposing](https://github.com/enockniyonkuru/drug_repurposing) — the pipeline, this site's source
- [cdrpipe-comparative-analysis](https://github.com/enockniyonkuru/cdrpipe-comparative-analysis) —
  manuscript analyses: the 233-disease CREEDS run, the autoimmune and endometriosis case studies,
  and threshold tuning

## Support

- Open an issue on [GitHub](https://github.com/enockniyonkuru/drug_repurposing/issues)
- Email [enock.niyonkuru@ucsf.edu](mailto:enock.niyonkuru@ucsf.edu)
