# Bioc devel (Dec 2026) warns "replacing previous import
# 'S4Arrays::makeNindexFromArrayViewport' by 'DelayedArray::...'" when
# SummarizedExperiment loads. The first test that loads VariantAnnotation
# then counts it, and the Windows job stops on "Tests generated warnings".
# Load it once here, quietly; the tests' own skip checks stay unchanged.
# Remove this file once Bioc devel loads SummarizedExperiment cleanly
suppressWarnings(requireNamespace("VariantAnnotation", quietly = TRUE))
