module Durian.Shader.Stage.Common (module Stage, default Class.Term) where

import Durian.Shader.Air.Instruct.Term qualified as Class (Term)
import Durian.Shader.Air.Module as Stage
import Durian.Shader.Emit as Stage
import Durian.Shader.Emit.Surface as Stage (componentName, sized)
import Durian.Shader.Emit.Value as Stage
import Durian.Shader.Environment as Stage
import Durian.Shader.Graph as Stage (Graph (..))
import Durian.Shader.Guest.Flow as Stage (Flow)
import Durian.Shader.Guest.Header as Stage
import Durian.Shader.Lower.Common as Stage (Plan (..), outputVariable)
import Durian.Shader.Stage.Assemble as Stage
import Durian.Shader.Stage.Assemble.Layout as Stage (Uses, Wrapper (..))
import Durian.Shader.Stage.Assemble.Parameter as Stage
import Durian.Shader.Stage.Assemble.Support as Stage
import Durian.Shader.Stage.Program as Stage
import Durian.Shader.Translation as Stage (Binding (..))
