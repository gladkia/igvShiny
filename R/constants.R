CAS_GENOMES <-
  c("hg38", "hg19", "mm10", "tair10", "custom", "dm6", "sacCer3")

BASIC_GENOMES <-
  c("hg38",
    "hg19",
    "mm10",
    "tair10",
    "rhos",
    "custom",
    "dm6",
    "sacCer3")

# fixed output of randomcoloR::distinctColorPalette(24); the package itself is
# not a dependency, as it pulls in V8 and blocked installs where it was missing
randomColors <-
  c("#7E3FE1", "#6CE5DC", "#D6A655", "#9FE5B4", "#DFE23E", "#DD88E1",
    "#8FCAE3", "#E7E3B3", "#8AA95C", "#7670D7", "#87E956", "#DCC9D9",
    "#619393", "#DC4AA2", "#8D6E94", "#D747DF", "#DA6249", "#71A0DC",
    "#DDEC87", "#C9E6DD", "#CCA48E", "#5BE795", "#E48BA4", "#D2AEE5")

state <- new.env(parent = emptyenv())
state[["userAddedTracks"]] <- list()
