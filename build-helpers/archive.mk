SOURCES := $(shell cat $(SOURCE_LIST))
OBJECTS := $(addprefix $(OBJ_DIR)/,$(addsuffix .o,$(SOURCES)))

$(OUTPUT): $(OBJECTS)
	mkdir -p $(dir $@)
	rm -f $@
	$(AR) rcs $@ $(OBJECTS)

$(OBJ_DIR)/%.o: $(SOURCE_ROOT)/%
	mkdir -p $(dir $@)
	$(CC) $(CPPFLAGS) $(CFLAGS) $(if $(filter %.S %.s,$(suffix $<)),$(ASMFLAGS)) -c $< -o $@

.PHONY: all
all: $(OUTPUT)
