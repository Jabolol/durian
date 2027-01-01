NAME     := Durian
BUNDLE   := dist/$(NAME).app
CONTENTS := $(BUNDLE)/Contents
LAUNCHER := $(CONTENTS)/MacOS/$(NAME)
CORE     := $(CONTENTS)/Helpers/durian
SEAL     := $(CONTENTS)/_CodeSignature/CodeResources

ASSETS   := app/Info.plist $(wildcard app/Resources/*)
COPIES   := $(ASSETS:app/%=$(CONTENTS)/%)
SWIFT    := app/Package.swift $(shell find app/Sources -type f)
HASKELL  := cabal.project $(shell find packages -type f -not -name '.*')

GOALS      := app run icon clean fclean re help
app_help   := build $(BUNDLE)
run_help   := build the app and open it
icon_help  := compile the icon, needs Xcode
clean_help := delete the build folders
fclean_help := delete the build folders and the app
re_help    := delete everything and build again
help_help  := show this list

ifeq ($(NO_COLOR)$(shell test -t 2 || echo plain),)
paint = \033[$(1)m
endif

build_mark := $(call paint,1;34)▲
copy_mark  := $(call paint,1;36)■
sign_mark  := $(call paint,1;35)◆
open_mark  := $(call paint,1;33)▶
erase_mark := $(call paint,1;31)✕
done_mark  := $(call paint,1;32)●
plain      := $(call paint,0)

step  = @printf '$($(1)_mark) %-6s$(plain) %s\n' '$(1)' '$(2)'
erase = $(foreach path,$(wildcard $(1)),$(call erase_one,$(path)))

define erase_one
$(call step,erase,$(1))
$(Q)rm -rf $(1)

endef

ifdef V
run = $(1)
else
Q := @
run = log=$$($(1) 2>&1) || { printf '%s\n' "$$log"; exit 1; }
endif

ifeq ($(MAKELEVEL),0)
MAKEFLAGS += --no-builtin-rules --jobs=2
endif

.SUFFIXES:
.DELETE_ON_ERROR:
.PHONY: $(GOALS)

app: $(SEAL)
	$(call step,done,$(BUNDLE))

$(SEAL): $(LAUNCHER) $(CORE) $(COPIES)
	$(call step,sign,$(BUNDLE))
	$(Q)$(call run,codesign --force --sign - $(BUNDLE))
	$(Q)touch $(BUNDLE) $@

$(LAUNCHER): $(SWIFT)
	$(call step,build,$@)
	$(Q)$(call run,swift build --package-path $(<D) -c release)
	$(Q)mkdir -p $(@D)
	$(Q)cp $(<D)/.build/release/$(@F) $@

$(CORE): $(HASKELL) $(SWIFT)
	$(call step,build,$@)
	$(Q)$(call run,cabal build exe:$(@F))
	$(Q)mkdir -p $(@D)
	$(Q)cp $$(cabal list-bin exe:$(@F)) $@

$(COPIES): $(CONTENTS)/%: app/%
	$(call step,copy,$@)
	$(Q)mkdir -p $(@D)
	$(Q)cp $< $@

run: app
	$(call step,open,$(BUNDLE))
	$(Q)open $(BUNDLE)

icon: app/$(NAME).icon
	$(call step,build,app/Resources)
	$(Q)$(call run,xcrun actool $< --compile app/Resources \
	    --app-icon $(basename $(<F)) --platform macosx \
	    --minimum-deployment-target 26.0 \
	    --output-partial-info-plist /dev/null)

clean:
	$(call erase,dist-newstyle app/.build)

fclean: clean
	$(call erase,dist)

re: fclean
	$(Q)$(MAKE) --no-print-directory app

help:
	@$(foreach goal,$(GOALS),printf '$(call paint,1;34)%-7s$(plain) %s\n' \
	    '$(goal)' '$($(goal)_help)';)
